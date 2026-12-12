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
	"plunger": Tier.WEAK,
	"poop_plush": Tier.WEAK,
	"balloon": Tier.MEDIUM,
	"mug": Tier.MEDIUM,
	"book": Tier.MEDIUM,
	"penguin_tumbler": Tier.MEDIUM,
	"soap": Tier.STRONG,
	"rubber_ball": Tier.STRONG,
	"microphone": Tier.STRONG,
	"piggy_bank": Tier.STRONG,
}


static func build(
	is_rematch: bool,
	rng: RandomNumberGenerator,
	previous_pool: PackedStringArray = PackedStringArray(),
) -> PackedStringArray:
	var items := PackedStringArray()
	for tier: Tier in [Tier.WEAK, Tier.MEDIUM, Tier.STRONG]:
		var candidates := PackedStringArray()
		for item: String in TIERS:
			if TIERS[item] == tier:
				candidates.append(item)
		for draw: int in 2:
			var index := rng.randi_range(0, candidates.size() - 1)
			items.append(candidates[index])
			candidates.remove_at(index)
	if is_rematch and previous_pool.size() == 6:
		var same := true
		for item: String in items:
			if item not in previous_pool:
				same = false
				break
		if same:
			var excluded := PackedStringArray()
			for item: String in TIERS:
				if item not in items:
					excluded.append(item)
			var replacement := excluded[rng.randi_range(0, excluded.size() - 1)]
			var start := 2 * (int(TIERS[replacement]) - 1)
			items[start + rng.randi_range(0, 1)] = replacement
	return items


## 资格由物品目录判定。这里只验证快照完整、归属正确且没有重复抽签项。
static func accepts_fixtures(fixtures: Dictionary[String, PackedStringArray]) -> bool:
	if fixtures.size() != DuelItems.PLAYABLE_IDS.size():
		return false
	for item: String in DuelItems.PLAYABLE_IDS:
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
