class_name DuelPool
extends RefCounted

enum Tier {
	NONE,
	WEAK,
	MEDIUM,
	STRONG,
}

const TIERS: Dictionary[String, Tier] = {
	"sponge": Tier.WEAK,
	"stapler": Tier.WEAK,
	"paper_ball": Tier.WEAK,
	"balloon": Tier.MEDIUM,
	"mug": Tier.MEDIUM,
	"book": Tier.MEDIUM,
	"soap": Tier.STRONG,
	"rubber_ball": Tier.STRONG,
}


static func build(rematch: bool, rng: RandomNumberGenerator) -> PackedStringArray:
	var items := PackedStringArray(["sponge", "stapler", "balloon", "mug", "soap", "rubber_ball"])
	if rematch:
		items[rng.randi_range(0, 1)] = "paper_ball"
		items[rng.randi_range(2, 3)] = "book"
	return items


## 资格由物品目录判定。这里只验证快照完整、归属正确且没有重复抽签项。
static func accepts_fixtures(fixtures: Dictionary[String, PackedStringArray]) -> bool:
	if fixtures.size() != TIERS.size():
		return false
	for item: String in TIERS:
		if not fixtures.has(item) or fixtures[item].is_empty():
			return false
		var prefix := item + "_gp_"
		var seen: Dictionary[String, bool] = { }
		for id: String in fixtures[item]:
			var index := id.trim_prefix(prefix).to_int()
			if index < 1 or index > 16 or id != prefix + str(index) or seen.has(id):
				return false
			seen[id] = true
	return true
