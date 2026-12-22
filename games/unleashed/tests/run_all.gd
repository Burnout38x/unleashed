extends SceneTree
## Runs every test in tests/ that follows the PASS / FAIL pattern, each in its own fresh engine
## process, and prints one line per test (its verdict line), then:
##   ALL PASS <count> tests     (exit 0)
##   SOME FAIL <names>          (exit 1)
## Which files count: every tests/*.gd whose source prints PASS and FAIL, except the helpers
## and tools in NOT_TESTS. A new test is picked up by being added to the folder.
## A test whose first lines contain "# needs-window" is listed as skipped (it needs a display:
## run it by hand, without --headless).
## A test fails when its output contains SCRIPT ERROR or Parse Error, even when its verdict
## line says PASS, when it exits non zero, or when it prints no verdict line.
## Run: godot --headless --path <project> --script res://games/unleashed/tests/run_all.gd

const TESTS_DIR := "res://games/unleashed/tests"
const MARKER := "# needs-window"
## Helpers, probes, benchmarks and tuning aids: not pass or fail tests.
const NOT_TESTS := ["run_all.gd", "autopilot.gd", "screenshots.gd", "bench_cars.gd", "tune_drift.gd", "_s10_probe.gd", "_dbg_tmp.gd"]
const BAD_OUTPUT := ["SCRIPT ERROR", "Parse Error"]


func _initialize() -> void:
	var names: Array[String] = []
	for file in DirAccess.get_files_at(TESTS_DIR):
		if file.ends_with(".gd") and not NOT_TESTS.has(file) and _is_test(TESTS_DIR + "/" + file):
			names.append(file)
	names.sort()
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var ran := 0
	var failed: Array[String] = []
	for file in names:
		var path := TESTS_DIR + "/" + file
		if _first_lines(path).contains(MARKER):
			print("%s: skipped (needs a window)" % file)
			continue
		var output: Array = []
		var code := OS.execute(OS.get_executable_path(),
			["--headless", "--path", project, "--script", path], output, true)
		ran += 1
		var text := String(output[0] if output.size() > 0 else "")
		var verdict := _verdict(text)
		var problem := ""
		for bad: String in BAD_OUTPUT:
			if text.contains(bad):
				problem = "  [%s in output]" % bad
				break
		print("%s: %s%s" % [file, verdict if not verdict.is_empty() else "(no verdict line)", problem])
		var passed := code == 0 and verdict.contains("PASS") and not verdict.contains("FAIL") and problem.is_empty()
		if not passed:
			failed.append(file.get_basename())
	if failed.is_empty():
		print("ALL PASS %d tests" % ran)
		quit(0)
	else:
		print("SOME FAIL %s" % " ".join(failed))
		quit(1)


## True when the file's source prints a PASS and a FAIL verdict.
func _is_test(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var src := f.get_as_text()
	return src.contains("PASS") and src.contains("FAIL")


## The last line that carries PASS or FAIL as a word (engine warnings may follow it).
func _verdict(text: String) -> String:
	var lines := text.strip_edges().split("\n")
	for i in range(lines.size() - 1, -1, -1):
		var line := lines[i].strip_edges()
		if line.contains(" PASS") or line.contains(" FAIL"):
			return line
	return ""


func _first_lines(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := ""
	for i in 5:
		if f.eof_reached():
			break
		text += f.get_line() + "\n"
	return text
