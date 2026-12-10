## AoEResolver — single source of truth for all AoE tile computations.
##
## Usage (from any script, no autoload needed):
##   var tiles = AoEResolver.get_tiles(spell.area, caster.grid_position, target_pos, grid.grid_size)
##   var desc  = AoEResolver.describe(spell.area)
##
## A spell writes its area as `area` with `shape` (spec §4.3); active skills,
## items and zone effects still write an `aoe` block with `type`. Both are
## read here: shape_of() takes either word.
##
## ─── Canonical AoE definition (in spell JSON "aoe" block) ───────────────────
##
##   "aoe": {
##     "type":        String  — shape identifier (see supported types below)
##     "size":        int     — primary dimension:
##                               circle/nova/around_caster → radius
##                               line/cone/cone_forward    → length
##                               cross                     → arm length
##                               band/vertical_line        → width
##     "width":       int     — secondary perpendicular dimension (line, band, cone)
##                              defaults to 1 for line, size for cone
##     "origin":      String  — "target" (default) | "caster" | "ground"
##                              where the shape anchors; "ground" = same as "target"
##     "safe_center": bool    — exclude the origin tile (default false)
##                              nova uses this to create a hollow ring
##     "upgradeable":  bool   — can size increase with skill level (data hint)
##     "upgrade_scaling": String — "radius"|"length"|"width"|"tiles" (data hint)
##   }
##
##   Legacy field "base_size" is accepted as an alias for "size".
##   Legacy field "radius" is accepted as an alias for "size".
##
## ─── Supported shape types ──────────────────────────────────────────────────
##
##   circle       — Diamond (Manhattan) circle; the most common AoE type.
##   nova         — Ring: only tiles at exactly radius distance (hollow donut).
##   around_caster— Circle centered on the caster regardless of target tile.
##   line         — Straight line from origin in caster→target direction.
##                  width=1: one tile wide; width=3: one tile each side.
##   arc          — Melee sweep: every tile within `size` reach on the facing
##                  side, `width` wide (default 3). size=1,width=3 is the three
##                  tiles in front of the attacker; size=2 extends it to spear
##                  reach. Geometrically a full-width line — kept as its own
##                  name so weapon sweeps read as sweeps in the data.
##   cone         — Expands from 1 tile at the tip to `width` at the far end.
##   cone_forward — Same as cone; direction is locked to caster facing (same impl).
##   cross        — Plus-sign (+): center + arm_length tiles in each cardinal direction.
##   band         — Strip spanning the full battlefield row or column.
##                  Direction determines orientation; size = strip thickness.
##   vertical_line— Full column at the origin's x coordinate (entire height).
##   field_of_view— All tiles the caster can see (the battlefield's line of
##                  sight; the whole grid when there is no battlefield).
##   wall         — A line `size` long ACROSS the aim (perpendicular to the
##                  caster→target direction), centred on the origin: a wall
##                  blocks rather than points (Raise Wall).
##
## ─── Adding a new AoE type ──────────────────────────────────────────────────
##
##   1. Write a private static func _my_shape(...) -> Array[Vector2i]
##   2. Add its "type" string to the match block in get_tiles()
##   3. Add its description string to describe()
##   That's it — all callers (combat_manager, combat_grid, combat_arena) pick it up.

class_name AoEResolver


## Returns all grid tiles covered by this AoE definition.
##
## aoe        — the spell's "aoe" Dictionary
## caster_pos — caster's current grid position
## target_pos — the tile the player/AI aimed at
## grid_size  — combat grid dimensions (from CombatGrid.grid_size)
static func get_tiles(aoe: Dictionary, caster_pos: Vector2i, target_pos: Vector2i,
		grid_size: Vector2i) -> Array[Vector2i]:
	var shape: String = shape_of(aoe)
	var size: int     = _resolve_size(aoe, grid_size)
	var origin: Vector2i = _resolve_origin(aoe, caster_pos, target_pos)

	match shape:
		"circle":
			return _circle(origin, size, grid_size)

		"nova":
			return _nova(origin, size, aoe.get("safe_center", true), grid_size)

		"around_caster":
			# Always centered on the caster; target_pos is ignored
			return _circle(caster_pos, size, grid_size)

		"line":
			var width: int = aoe.get("width", 1)
			return _line(origin, _dir4(caster_pos, target_pos), size, width, grid_size)

		"arc":
			# Full width at every step, unlike cone which tapers to a 1-tile tip.
			var arc_width: int = aoe.get("width", 3)
			return _line(origin, _dir4(caster_pos, target_pos), size, arc_width, grid_size)

		"cone", "cone_forward":
			# cone_forward direction is locked to caster's facing by the caller;
			# the geometry is identical to cone from this resolver's perspective.
			var width: int = aoe.get("width", size)
			return _cone(origin, _dir4(caster_pos, target_pos), size, width, grid_size)

		"cross":
			return _cross(origin, size, grid_size)

		"band":
			# size = strip thickness (width of the band)
			return _band(origin, _dir4(caster_pos, target_pos), size, grid_size)

		"vertical_line":
			# Full column at origin.x — "size" is ignored
			return _vertical_line(origin, grid_size)

		"field_of_view":
			return _field_of_view(caster_pos, grid_size)

		"wall":
			return _wall(origin, _dir4(caster_pos, target_pos), size, grid_size)

		_:
			push_warning("AoEResolver: unknown shape '%s', falling back to circle" % shape)
			return _circle(origin, size, grid_size)


## Returns a human-readable description of this AoE for UI tooltips and logs.
static func describe(aoe: Dictionary) -> String:
	var shape_text: String = _describe_shape(aoe)
	# `falloff`: % of the damage per ring (perks P2: Impaling Strike).
	var falloff: Array = aoe.get("falloff", [])
	if not falloff.is_empty():
		shape_text += ", damage by ring %s%%" % "/".join(PackedStringArray(falloff.map(func(v): return str(int(v)))))
	return shape_text


static func _describe_shape(aoe: Dictionary) -> String:
	var shape:  String = shape_of(aoe)
	var raw_size = aoe.get("size", aoe.get("base_size", aoe.get("radius", 2)))
	if not (raw_size is int or raw_size is float):
		return "AoE (%s, the whole battlefield)" % shape if str(raw_size) == "battlefield" \
			else "AoE (%s)" % shape
	var size:   int    = int(raw_size)
	var origin: String = aoe.get("origin", "target")
	var width:  int    = aoe.get("width", 1)

	match shape:
		"circle":
			if origin == "caster":
				return "Circle (radius %d, caster-centered)" % size
			return "Circle (radius %d)" % size

		"nova":
			return "Nova ring (radius %d)" % size

		"around_caster":
			return "Circle around caster (radius %d)" % size

		"line":
			if width > 1:
				return "Line (length %d, width %d)" % [size, width]
			return "Line (length %d)" % size

		"arc":
			var arc_width: int = aoe.get("width", 3)
			return "Arc (%d tiles wide, reach %d)" % [arc_width, size]

		"cone", "cone_forward":
			return "Cone (length %d)" % size

		"cross":
			return "Cross + (arm length %d)" % size

		"band":
			return "Band (thickness %d, full row/column)" % size

		"vertical_line":
			return "Full column"

		"field_of_view":
			return "All visible tiles"

		"wall":
			return "Wall (%d tiles across)" % size

		_:
			return "AoE (%s, size %d)" % [shape, size]


## Shapes that march outward from the origin along a facing direction. Their
## first covered ring is one tile out; every other shape's first ring is the
## origin tile itself.
const DIRECTIONAL_SHAPES: Array[String] = ["line", "arc", "cone", "cone_forward"]


## Damage multiplier for one tile of an area, from the `falloff` list.
##
## `falloff` is OPT-IN: an aoe block without it returns 1.0 for every tile, so
## areas damage evenly exactly as they always have. It must stay that way —
## most areas should hit evenly, and a silent default here would be a balance
## change wearing a refactor's clothes.
##
##   "falloff": [100, 60]   ring 0 -> 1.0, ring 1 -> 0.6, ring 2+ -> 0.6
##
## The list is indexed by ring WITHIN THE SHAPE, not by raw distance from the
## origin. A caster-anchored line puts its first target at distance 1, so
## indexing by distance would hand that target the second entry — which is
## exactly the bug that made impaling_strike deal 80% to both tiles instead of
## 100 and 60.
static func falloff_at(aoe: Dictionary, caster_pos: Vector2i, target_pos: Vector2i,
		tile: Vector2i) -> float:
	var falloff: Array = aoe.get("falloff", [])
	if falloff.is_empty():
		return 1.0

	var ring: int = ring_of(aoe, caster_pos, target_pos, tile)
	if ring < 0:
		return 1.0
	var index: int = mini(ring, falloff.size() - 1)
	return float(falloff[index]) / 100.0


## Which ring of the shape a tile falls in. 0 is the first ring the shape
## actually covers. Returns -1 for a tile the shape does not reach.
static func ring_of(aoe: Dictionary, caster_pos: Vector2i, target_pos: Vector2i,
		tile: Vector2i) -> int:
	var origin: Vector2i = _resolve_origin(aoe, caster_pos, target_pos)
	var shape: String = shape_of(aoe)

	if shape in DIRECTIONAL_SHAPES:
		# Project the tile onto the facing direction to recover the step index
		# the shape builder used. This works for the diagonal directions _dir4
		# can return as well as the cardinals, because dividing by the
		# direction's own squared length normalises both cases.
		var direction: Vector2i = _dir4(caster_pos, target_pos)
		var delta: Vector2i = tile - origin
		var span: int = direction.x * direction.x + direction.y * direction.y
		if span == 0:
			return -1
		var step: int = (delta.x * direction.x + delta.y * direction.y) / span
		return step - 1 if step >= 1 else -1

	# Centred shapes include the origin, and _circle measures in Manhattan
	# distance, so the ring is that distance.
	return absi(tile.x - origin.x) + absi(tile.y - origin.y)


# ─── Internal helpers ─────────────────────────────────────────────────────────

## The shape of an area: `shape` (a spell's `area`, spec §4.3) or `type` (the
## `aoe` blocks active skills, items and zone effects still write).
static func shape_of(aoe: Dictionary) -> String:
	return str(aoe.get("shape", aoe.get("type", "circle")))


## Resolve the primary size value, accepting legacy field names.
## The whole field's width for the word "battlefield" (a spell's `area`), the
## old engine word "battlefield_width", or the -1 sentinel; 2 for any other word.
static func _resolve_size(aoe: Dictionary, grid_size: Vector2i) -> int:
	var raw = aoe.get("size", aoe.get("base_size", aoe.get("radius", 2)))
	if raw is int or raw is float:
		var s: int = int(raw)
		return grid_size.x if s < 0 else s  # -1 sentinel = full width
	if str(raw) in ["battlefield", "battlefield_width"]:
		return grid_size.x
	return 2  # fallback for unexpected string values


## Determine the AoE's anchor point from the "origin" field.
## "around_caster" type always uses caster_pos regardless of origin field.
static func _resolve_origin(aoe: Dictionary, caster_pos: Vector2i,
		target_pos: Vector2i) -> Vector2i:
	if shape_of(aoe) == "around_caster":
		return caster_pos
	match aoe.get("origin", "target"):
		"caster":
			return caster_pos
		"target", "ground", _:
			return target_pos


## 8-directional unit vector from from_pos toward to_pos.
## Rounds the caster→target angle to the nearest 45° and returns one of the
## 8 compass directions (including diagonals).
## Returns Vector2i(1, 0) if positions are equal.
static func _dir4(from_pos: Vector2i, to_pos: Vector2i) -> Vector2i:
	var delta = to_pos - from_pos
	if delta == Vector2i.ZERO:
		return Vector2i(1, 0)
	var angle = atan2(float(delta.y), float(delta.x))
	# Round to nearest 45° sector (0–7)
	var idx: int = int(round(angle / (PI / 4.0))) % 8
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1),
		Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)
	]
	return dirs[(idx + 8) % 8]


## Bounds check: is this position within the grid?
static func _in_bounds(pos: Vector2i, grid_size: Vector2i) -> bool:
	return pos.x >= 0 and pos.x < grid_size.x \
		and pos.y >= 0 and pos.y < grid_size.y


# ─── Shape implementations ────────────────────────────────────────────────────

## CIRCLE — Manhattan distance diamond centered on `center`. Deliberately a
## diamond although ranges and walking count a diagonal as one step: a square
## would nearly double every area (Olaf, 2026-12-10).
## radius=1 → 5 tiles, radius=2 → 13 tiles, radius=3 → 25 tiles.
static func _circle(center: Vector2i, radius: int, grid_size: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for x in range(-radius, radius + 1):
		for y in range(-radius, radius + 1):
			if absi(x) + absi(y) <= radius:
				var pos = center + Vector2i(x, y)
				if _in_bounds(pos, grid_size):
					tiles.append(pos)
	return tiles


## NOVA — hollow ring: only tiles at distance == radius.
## safe_center=true (default): donut ring, center excluded.
## safe_center=false: filled circle minus center tile.
static func _nova(center: Vector2i, radius: int, safe_center: bool,
		grid_size: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for x in range(-radius, radius + 1):
		for y in range(-radius, radius + 1):
			var dist = absi(x) + absi(y)
			var include: bool = (dist == radius) if safe_center else (dist > 0 and dist <= radius)
			if include:
				var pos = center + Vector2i(x, y)
				if _in_bounds(pos, grid_size):
					tiles.append(pos)
	return tiles


## LINE — straight path of `length` tiles from `origin` in `direction`.
## width=1: single-tile line. width=3: 1 tile on each perpendicular side.
static func _line(origin: Vector2i, direction: Vector2i, length: int, width: int,
		grid_size: Vector2i) -> Array[Vector2i]:
	var perp     = Vector2i(-direction.y, direction.x)  # 90° rotation
	var half_w   = width / 2
	var tiles: Array[Vector2i] = []
	for step in range(1, length + 1):
		for w in range(-half_w, half_w + 1):
			var pos = origin + direction * step + perp * w
			if _in_bounds(pos, grid_size):
				tiles.append(pos)
	return tiles


## CONE — expands outward from origin toward target.
## Tip (step 1) is 1 tile wide; widens by 2 each step up to base_width.
## Example: length=3, base_width=5 → widths [1, 3, 5] at steps 1-3.
static func _cone(origin: Vector2i, direction: Vector2i, length: int, base_width: int,
		grid_size: Vector2i) -> Array[Vector2i]:
	var perp      = Vector2i(-direction.y, direction.x)
	var max_half  = (base_width - 1) / 2
	var tiles: Array[Vector2i] = []
	for step in range(1, length + 1):
		var half_w = min(step - 1, max_half)
		for w in range(-half_w, half_w + 1):
			var pos = origin + direction * step + perp * w
			if _in_bounds(pos, grid_size):
				tiles.append(pos)
	return tiles


## CROSS — plus-sign: center tile + `arm_length` tiles in each of the 4 cardinal directions.
static func _cross(center: Vector2i, arm_length: int, grid_size: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	if _in_bounds(center, grid_size):
		tiles.append(center)
	for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		for step in range(1, arm_length + 1):
			var pos = center + dir * step
			if _in_bounds(pos, grid_size):
				tiles.append(pos)
	return tiles


## BAND — strip of `thickness` tiles spanning the full row or column.
## If the caster→target direction is horizontal, the band is a vertical column strip.
## If vertical, the band is a horizontal row strip.
## thickness=1: one row/column; thickness=3: one row/column plus one on each side.
static func _band(origin: Vector2i, direction: Vector2i, thickness: int,
		grid_size: Vector2i) -> Array[Vector2i]:
	var half_t = thickness / 2
	var tiles: Array[Vector2i] = []
	if direction.x != 0:
		# Moving left/right → band is vertical columns centered at origin.x
		for offset in range(-half_t, half_t + 1):
			for y in range(grid_size.y):
				var pos = Vector2i(origin.x + offset, y)
				if _in_bounds(pos, grid_size):
					tiles.append(pos)
	else:
		# Moving up/down → band is horizontal rows centered at origin.y
		for offset in range(-half_t, half_t + 1):
			for x in range(grid_size.x):
				var pos = Vector2i(x, origin.y + offset)
				if _in_bounds(pos, grid_size):
					tiles.append(pos)
	return tiles


## VERTICAL_LINE — entire column at origin.x (full grid height).
## The "size" field is ignored; the column always spans the whole battlefield.
static func _vertical_line(origin: Vector2i, grid_size: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for y in range(grid_size.y):
		var pos = Vector2i(origin.x, y)
		if _in_bounds(pos, grid_size):
			tiles.append(pos)
	return tiles


## FIELD_OF_VIEW — all tiles visible to the caster.
## Currently returns the whole grid. Replace with a proper LOS raycast once
## obstacle / elevation data is available in CombatGrid.
static func _field_of_view(caster_pos: Vector2i, grid_size: Vector2i) -> Array[Vector2i]:
	var grid = CombatManager.combat_grid
	var tiles: Array[Vector2i] = []
	for x in range(grid_size.x):
		for y in range(grid_size.y):
			var tile := Vector2i(x, y)
			if grid == null or tile == caster_pos or grid.has_line_of_sight(caster_pos, tile):
				tiles.append(tile)
	return tiles


## `size` tiles across `facing`, centred on `origin`.
static func _wall(origin: Vector2i, facing: Vector2i, size: int,
		grid_size: Vector2i) -> Array[Vector2i]:
	var across := Vector2i(-facing.y, facing.x)
	var half: int = size / 2
	var tiles: Array[Vector2i] = []
	for step in range(-half, size - half):
		var tile: Vector2i = origin + across * step
		if tile.x >= 0 and tile.y >= 0 and tile.x < grid_size.x and tile.y < grid_size.y:
			tiles.append(tile)
	return tiles
