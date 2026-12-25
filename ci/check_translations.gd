extends SceneTree

## Verify English and German translations load after a CSV reimport.
## Used by the opt-in Godot 4.9 trial workflow: 4.9 drops SMAZ compression
## from OptimizedTranslation (godotengine/godot#124733).

const TRANSLATION_PATHS: Dictionary = {
	"en": "res://translations/translations.en.translation",
	"de": "res://translations/translations.de.translation",
}

## Longer strings that previously went through SMAZ / OptimizedTranslation.
const EXPECTED: Dictionary = {
	"en":
	{
		"TITLE": "Magic Square",
		"NEW_GAME": "New Game",
		"HINT": "Hint",
		"STATUS_CORRECT": "Correct! Well done!",
		"SUBTITLE": "Make all rows, columns, and diagonals sum to the target",
		"STATS_HINT_RULE": "Puzzles solved with hints count as solved, but set no best time.",
		"TARGET_SUM": "Target Sum: %d",
	},
	"de":
	{
		"TITLE": "Magisches Quadrat",
		"NEW_GAME": "Neues Spiel",
		"HINT": "Tipp",
		"STATUS_CORRECT": "Richtig! Gut gemacht!",
		"SUBTITLE": "Alle Zeilen, Spalten und Diagonalen sollen die Zielsumme ergeben",
		"STATS_HINT_RULE":
		"Mit Tipps geloeste Puzzles zaehlen als geloest, setzen aber keine Bestzeit.",
		"TARGET_SUM": "Zielsumme: %d",
	},
}


func _init() -> void:
	var failed: bool = false
	for locale: String in ["en", "de"]:
		if not _check_locale(locale):
			failed = true
	if failed:
		push_error("Translation load check failed")
		quit(1)
		return
	print("English and German translations loaded")
	quit(0)


func _check_locale(locale: String) -> bool:
	var path: String = str(TRANSLATION_PATHS[locale])
	if not ResourceLoader.exists(path):
		push_error("Missing imported translation: %s" % path)
		return false

	var resource: Resource = load(path)
	if resource == null:
		push_error("Failed to load translation resource: %s" % path)
		return false
	if not (resource is Translation):
		push_error("%s is %s, expected Translation" % [path, resource.get_class()])
		return false

	var translation: Translation = resource
	if translation.locale != locale:
		push_error("%s locale is '%s', expected '%s'" % [path, translation.locale, locale])
		return false

	# OptimizedTranslation does not expose get_message_list(); look up keys instead.
	print("%s class=%s locale=%s" % [path, resource.get_class(), locale])

	TranslationServer.set_locale(locale)
	var expected: Dictionary = EXPECTED[locale]
	var ok: bool = true
	for key: String in expected.keys():
		var want: String = str(expected[key])
		var got_resource: String = translation.get_message(key)
		var got_server: String = String(TranslationServer.translate(key))
		if got_resource != want:
			push_error(
				"%s resource %s: got '%s', expected '%s'" % [locale, key, got_resource, want]
			)
			ok = false
		if got_server != want:
			push_error(
				"%s TranslationServer %s: got '%s', expected '%s'" % [locale, key, got_server, want]
			)
			ok = false
		if got_server == key:
			push_error("%s TranslationServer returned the untranslated key %s" % [locale, key])
			ok = false
	return ok
