class_name Difficulty
extends RefCounted
## The one difficulty ladder (normalization loose ends, spec
## docs/superpowers/specs/2026-12-07-normalization-loose-ends-design.md 5.1).
##
## Six words, used everywhere a thing is harder or easier: how big a fight is,
## how hard an event roll is, how hard a save is. There are no other words and
## no aliases; tools/validate_data.py refuses anything else in the data.
##
##   fights  encounter_budgets.json -> difficulty -> <word> -> xp_multiplier
##           (the party's XP budget is realm base x band x this)
##   rolls   ROLL_DC below: the DC is the party's best value + this
##   saves   SAVE_SHIFT below: added to the save DC (SaveSystem.dc_for)

## The words, easiest first. Python tools read this list from this file.
static var WORDS: Array[String] = VocabData.list("Difficulty", "WORDS")

## An event roll's DC: the best party value plus this.
static var ROLL_DC: Dictionary = VocabData.dict("Difficulty", "ROLL_DC")

## A save's DC shift.
static var SAVE_SHIFT: Dictionary = VocabData.dict("Difficulty", "SAVE_SHIFT")

## The words the game used before the ladder, as the ladder says them. Only
## an old game save can still hold one of these (a map mob's difficulty).
static var OLD_WORDS: Dictionary = VocabData.dict("Difficulty", "OLD_WORDS")


## True when `word` is a ladder word.
static func is_word(word: String) -> bool:
	return word in WORDS


## A ladder word for `word`: itself if it is one, the ladder's name for an old
## word, else "medium" (with a warning, for a word nothing knows).
static func from_old(word: String) -> String:
	if word in WORDS:
		return word
	if OLD_WORDS.has(word):
		return str(OLD_WORDS[word])
	if word != "":
		push_warning("Difficulty: unknown difficulty '%s', using medium" % word)
	return "medium"
