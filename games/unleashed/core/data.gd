extends RefCounted
## JSON by path, with a size limit and type checks, whole numbers back as int
## (JSON only has floats), and a small schema check. No exceptions: failures
## come back as plain words.
##
##   var r := Data.load_json("res://games/unleashed/cars/rocket.json", 65536)
##   if r.ok: use(r.data) else: push_warning(r.error)
##   var problem := Data.check_schema(r.data, {"id": TYPE_STRING, "grip": TYPE_FLOAT, "note?": TYPE_STRING})
##   # "" when fine, else the first problem in words. A key ending in "?" is optional.
##   # TYPE_FLOAT accepts a whole number too; TYPE_INT accepts only whole numbers.

const DEFAULT_MAX_BYTES := 262144
## Whole floats above this magnitude are left as floats (an int could not hold them exactly).
const MAX_SAFE := 9007199254740992.0


## Reads a JSON file. Returns {ok: bool, data: Variant, error: String}.
## expect_type: TYPE_DICTIONARY (default), TYPE_ARRAY, or TYPE_NIL for any.
static func load_json(path: String, max_bytes: int = DEFAULT_MAX_BYTES, expect_type: int = TYPE_DICTIONARY) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _fail("File not found: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("Could not open %s (error %d)" % [path, FileAccess.get_open_error()])
	var size := file.get_length()
	if size > max_bytes:
		file.close()
		return _fail("%s is %d bytes, over the limit of %d" % [path, size, max_bytes])
	var text := file.get_as_text()
	file.close()
	return parse_json(text, expect_type, path)


## Same checks for text already in memory.
static func parse_json(text: String, expect_type: int = TYPE_DICTIONARY, label: String = "JSON") -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _fail("%s is not valid JSON (line %d: %s)" % [label, json.get_error_line(), json.get_error_message()])
	var data: Variant = ints_restored(json.data)
	if expect_type != TYPE_NIL and typeof(data) != expect_type:
		return _fail("%s holds %s, expected %s" % [label, type_string(typeof(data)), type_string(expect_type)])
	return {"ok": true, "data": data, "error": ""}


## Copy of value with every whole-number float (1.0) turned into int (1), deeply.
static func ints_restored(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			var f: float = value
			if is_finite(f) and f == floorf(f) and absf(f) < MAX_SAFE:
				return int(f)
			return f
		TYPE_ARRAY:
			var out: Array = []
			for item: Variant in value:
				out.append(ints_restored(item))
			return out
		TYPE_DICTIONARY:
			var out := {}
			for key: Variant in value:
				out[key] = ints_restored(value[key])
			return out
	return value


## Checks a dictionary against {key: TYPE_x}. Returns "" if it fits, else the
## first problem in words. Keys ending in "?" are optional. Extra keys are allowed.
static func check_schema(data: Variant, schema: Dictionary) -> String:
	if typeof(data) != TYPE_DICTIONARY:
		return "Expected an object but found %s" % type_string(typeof(data))
	var dict: Dictionary = data
	for raw_key: String in schema:
		var optional := raw_key.ends_with("?")
		var key := raw_key.trim_suffix("?")
		var want: int = schema[raw_key]
		if not dict.has(key):
			if optional:
				continue
			return "Missing required key \"%s\"" % key
		var got := typeof(dict[key])
		if got == want or (want == TYPE_FLOAT and got == TYPE_INT):
			continue
		return "Key \"%s\" should be %s but is %s" % [key, type_string(want), type_string(got)]
	return ""


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "data": null, "error": message}
