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
const WORDS: Array[String] = ["trivial", "easy", "medium", "hard", "very_hard", "impossible"]

## An event roll's DC: the best party value plus this.
const ROLL_DC: Dictionary = {
	"trivial":    2,
	"easy":       5,
	"medium":     9,
	"hard":       13,
	"very_hard":  17,
	"impossible": 20,
}

## A save's DC shift.
const SAVE_SHIFT: Dictionary = {
	"trivial":    -8,
	"easy":       -4,
	"medium":     0,
	"hard":       4,
	"very_hard":  8,
	"impossible": 12,
}

## The words the game used before the ladder, as the ladder says them. Only
## an old game save can still hold one of these (a map mob's difficulty).
const OLD_WORDS: Dictionary = {
	"normal": "medium",
	"moderate": "medium",
	"difficult": "hard",
	"very_difficult": "very_hard",
	"almost_impossible": "impossible",
	"brutal": "very_hard",
	"boss": "impossible",
}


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
