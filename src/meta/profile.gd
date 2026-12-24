class_name Profile
extends RefCounted
## Persistent meta progression: Renown balance, bought upgrades and unlocks, unlocked difficulty.
## Saved as JSON (default user://profile.json). `record_run` banks a finished run and saves.

const VERSION := 1
const DEFAULT_PATH := "user://profile.json"

var path := DEFAULT_PATH  ## "" = never written to disk (dev runs, tests)
var renown := 0           ## spendable balance
var renown_total := 0     ## earned over all runs
var upgrades: Dictionary = {}  ## id -> tiers bought
var unlocks: Array = []        ## unlock ids
var heat_unlocked := 0         ## highest difficulty that may be chosen
var runs := 0
var wins := 0
var best_heat_won := -1
var last_run: Dictionary = {}  ## {won, heat, faction, days, play_seconds, renown, parts: [[label, value]]}


static func load_from(p_path: String) -> Profile:
	var pr := Profile.new()
	pr.path = p_path
	if p_path == "" or not FileAccess.file_exists(p_path):
		return pr
	var json := JSON.new()
	var parsed = json.data if json.parse(FileAccess.get_file_as_string(p_path)) == OK else null
	if not parsed is Dictionary:
		push_warning("Profile at %s is unreadable; starting fresh." % p_path)
		return pr
	var d: Dictionary = parsed
	pr.renown = int(d.get("renown", 0))
	pr.renown_total = int(d.get("renown_total", 0))
	for k in d.get("upgrades", {}):
		pr.upgrades[k] = int(d["upgrades"][k])
	pr.unlocks = d.get("unlocks", [])
	pr.heat_unlocked = int(d.get("heat_unlocked", 0))
	pr.runs = int(d.get("runs", 0))
	pr.wins = int(d.get("wins", 0))
	pr.best_heat_won = int(d.get("best_heat_won", -1))
	pr.last_run = d.get("last_run", {})
	return pr


func to_dict() -> Dictionary:
	return {"version": VERSION, "renown": renown, "renown_total": renown_total, "upgrades": upgrades,
		"unlocks": unlocks, "heat_unlocked": heat_unlocked, "runs": runs, "wins": wins,
		"best_heat_won": best_heat_won, "last_run": last_run}


## Writes atomically (temp file + rename) so a crash mid-write can't lose the profile.
func save() -> bool:
	if path == "":
		return true
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Can't write profile to %s" % tmp)
		return false
	f.store_string(JSON.stringify(to_dict(), "  "))
	f.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path)) == OK


# --- Spending -------------------------------------------------------------------------

func upgrade_level(id: String) -> int:
	return int(upgrades.get(id, 0))


## Cost of the next tier, or -1 when maxed.
func next_cost(id: String) -> int:
	var costs: Array = Meta.upgrade(id)["costs"]
	var lvl := upgrade_level(id)
	return -1 if lvl >= costs.size() else int(costs[lvl])


func buy_upgrade(id: String) -> bool:
	var cost := next_cost(id)
	if cost < 0 or renown < cost:
		return false
	renown -= cost
	upgrades[id] = upgrade_level(id) + 1
	save()
	return true


func has_unlock(id: String) -> bool:
	return unlocks.has(id)


func buy_unlock(id: String) -> bool:
	var u := Meta.unlock(id)
	if u.is_empty() or has_unlock(id) or renown < int(u["cost"]):
		return false
	renown -= int(u["cost"])
	unlocks.append(id)
	save()
	return true


func factions() -> Array:
	var f := ["bastion"]
	if has_unlock("faction_mire"):
		f.append("mire")
	return f


func run_mods(heat: int) -> Dictionary:
	return Meta.mods_for(upgrades, clampi(heat, 0, heat_unlocked), unlocks)


# --- Banking a run ---------------------------------------------------------------

## True if this run (by run_id) was the last one banked, e.g. a stale mid-run save after a crash.
func already_banked(run: RunState) -> bool:
	return run.run_id != 0 and int(last_run.get("run_id", 0)) == run.run_id


## Adds a finished run's Renown and stats, unlocks the next difficulty on a win at the
## highest unlocked one, and saves. Safe to call more than once per run.
func record_run(run: RunState) -> void:
	if run.recorded or not run.over:
		return
	if already_banked(run):
		run.recorded = true
		return
	run.recorded = true
	var earned := run.renown()
	renown += earned
	renown_total += earned
	runs += 1
	var heat := int(run.mods.get("heat", 0))
	if run.won:
		wins += 1
		best_heat_won = maxi(best_heat_won, heat)
		if heat >= heat_unlocked and heat_unlocked < Meta.max_heat():
			heat_unlocked = heat + 1
	last_run = {"run_id": run.run_id, "seed": run.seed_value, "won": run.won, "heat": heat, "faction": run.faction, "days": mini(run.day, run.day_limit),
		"play_seconds": int(run.play_seconds), "renown": earned, "parts": run.renown_parts()}
	save()
