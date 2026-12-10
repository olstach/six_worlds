class_name VocabData
extends RefCounted
## VocabData - reads resources/data/vocab.json, the vocabulary of the game's
## data language (content editor phase 1, spec
## docs/superpowers/specs/2026-12-09-content-editor-design.md 5.1).
##
## The lists the data may use (ops, stats, flags, triggers ...) used to be
## `const` literals in GDScript, and the Python tools read them back with
## regexes. Now they live in one JSON file that both languages read. The file
## is grouped by the class that uses each list, so a name in the code and a
## key in the file are the same word:
##
##     {"EffectVocab": {"OPS": ["damage", ...]}, "Zone": {"TRIGGERS": [...]}}
##
## A class keeps its familiar name for each list by declaring
##     static var OPS: Array[String] = VocabData.list("EffectVocab", "OPS")
## so the rest of the code still writes EffectVocab.OPS as before.
##
## Nothing here depends on an autoload: static vars are filled when their
## class is first used, which can be before any autoload exists (tool
## scripts, the parse check), so the file is loaded on the first lookup.

const PATH: String = "res://resources/data/vocab.json"

static var _data: Dictionary = {}
static var _loaded: bool = false


## The list `name` of `owner`, as a typed Array[String].
static func list(owner: String, name: String) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = _lookup(owner, name)
	if typeof(raw) != TYPE_ARRAY:
		push_error("VocabData: %s.%s is not a list" % [owner, name])
		return out
	for v in raw:
		out.append(str(v))
	return out


## The dictionary `name` of `owner`. Whole numbers inside it are ints, as
## they were when the dictionary was a GDScript literal.
static func dict(owner: String, name: String) -> Dictionary:
	var raw: Variant = _lookup(owner, name)
	if typeof(raw) != TYPE_DICTIONARY:
		push_error("VocabData: %s.%s is not a dictionary" % [owner, name])
		return {}
	return raw


## A whole number, e.g. the default trigger limit.
static func integer(owner: String, name: String) -> int:
	return int(_lookup(owner, name))


## A number that may have a fraction.
static func number(owner: String, name: String) -> float:
	return float(_lookup(owner, name))


## A single word or prefix, e.g. "summons.".
static func text(owner: String, name: String) -> String:
	return str(_lookup(owner, name))


## Any data file under resources/data, parsed, with whole numbers as ints the
## same way the vocabulary's are. For content tables that used to be GDScript
## literals (wounds.json, worlds.json, relationships.json): the code that
## used them expects ints where the literal had them.
static func data_file(file_name: String) -> Dictionary:
	var path := "res://resources/data/" + file_name
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("VocabData: cannot open %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("VocabData: %s is not a JSON object" % path)
		return {}
	return _ints(parsed)


## Every owner and its names, for tools that list the vocabulary.
static func all() -> Dictionary:
	_ensure_loaded()
	return _data


static func _lookup(owner: String, name: String) -> Variant:
	_ensure_loaded()
	var group: Variant = _data.get(owner)
	if typeof(group) != TYPE_DICTIONARY or not (group as Dictionary).has(name):
		push_error("VocabData: %s has no %s.%s" % [PATH, owner, name])
		return null
	return (group as Dictionary)[name]


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		push_error("VocabData: cannot open %s" % PATH)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("VocabData: %s is not a JSON object" % PATH)
		return
	_data = _ints(parsed)


## Godot's JSON parser returns every number as a float. The vocabulary has no
## fractional numbers that are whole (tools/build_vocab.py reports any), so a
## whole-valued float here was an int in the GDScript literal and is one again.
static func _ints(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			var f: float = v
			if f == floorf(f) and absf(f) < 1e15:
				return int(f)
			return f
		TYPE_ARRAY:
			var out: Array = []
			for x in v:
				out.append(_ints(x))
			return out
		TYPE_DICTIONARY:
			var d: Dictionary = {}
			for k in v:
				d[k] = _ints(v[k])
			return d
	return v
