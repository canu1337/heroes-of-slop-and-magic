class_name Economy
extends RefCounted
## Economy constants loaded from data/economy.json.

const PATH := "res://data/economy.json"

static var _data: Dictionary = {}


static func get_value(key: String) -> Variant:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _data[key]


static func resources() -> Array:
	return get_value("resources")


## Gold-equivalent value of an amount of a resource (for scoring).
static func resource_value(res: String, amount: int) -> int:
	return amount if res == "gold" else amount * UnitType.RARE_RESOURCE_VALUE


static func can_afford(stock: Dictionary, cost: Dictionary, times := 1) -> bool:
	for r in cost:
		if stock.get(r, 0) < cost[r] * times:
			return false
	return true


## How many units of a cost the stock can pay for.
static func max_affordable(stock: Dictionary, cost: Dictionary) -> int:
	var n := 1 << 30
	for r in cost:
		if cost[r] > 0:
			n = mini(n, stock.get(r, 0) / cost[r])
	return n
