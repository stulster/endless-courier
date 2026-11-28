class_name Progress
extends RefCounted
## Money and upgrade tiers: everything the shop sells (docs/DESIGN.md → Progression).

enum Item { SHOES, BAG, BIKE }

## Price of the *next* tier, indexed by the current tier.
const SHOE_PRICES: Array[int] = [60, 150, 300]
const SHOE_SPEED_STEP := 0.10
const BAG_PRICES: Array[int] = [120, 300]
const BIKE_PRICE := 600

var money := 0
var shoes := 0
## Extra bag slots bought (capacity = 1 + bag).
var bag := 0
var bike := false


func bag_capacity() -> int:
	return 1 + bag


func walk_speed_multiplier() -> float:
	return 1.0 + SHOE_SPEED_STEP * shoes


## Price of the next tier of `item`, or -1 if it's maxed out.
func price(item: Item) -> int:
	match item:
		Item.SHOES:
			return SHOE_PRICES[shoes] if shoes < SHOE_PRICES.size() else -1
		Item.BAG:
			return BAG_PRICES[bag] if bag < BAG_PRICES.size() else -1
		Item.BIKE:
			return -1 if bike else BIKE_PRICE
	return -1


func can_buy(item: Item) -> bool:
	var p := price(item)
	return p >= 0 and money >= p


func buy(item: Item) -> bool:
	if not can_buy(item):
		return false
	money -= price(item)
	match item:
		Item.SHOES:
			shoes += 1
		Item.BAG:
			bag += 1
		Item.BIKE:
			bike = true
	return true


func to_dict() -> Dictionary:
	return {"money": money, "shoes": shoes, "bag": bag, "bike": bike}


static func from_dict(d: Dictionary) -> Progress:
	var p := Progress.new()
	p.money = maxi(0, int(d.get("money", 0)))
	p.shoes = clampi(int(d.get("shoes", 0)), 0, SHOE_PRICES.size())
	p.bag = clampi(int(d.get("bag", 0)), 0, BAG_PRICES.size())
	p.bike = bool(d.get("bike", false))
	return p
