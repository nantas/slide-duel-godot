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


static func match_tiers(
	fixtures: Dictionary[String, PackedStringArray]
) -> Dictionary[String, Tier]:
	var tiers := TIERS.duplicate()
	for id: String in DuelItems.SAMPLE_IDS:
		if fixtures.has(id):
			tiers[id] = Tier.MEDIUM
	return tiers


static func validate_tiers(tiers: Dictionary[String, Tier]) -> bool:
	for tier: Tier in [Tier.WEAK, Tier.MEDIUM, Tier.STRONG]:
		var count := 0
		for item: String in tiers:
			if tiers[item] == tier:
				count += 1
		if count < 2:
			return false
	return true


static func build(
	is_rematch: bool,
	rng: RandomNumberGenerator,
	previous_pool: PackedStringArray = PackedStringArray(),
	tiers: Dictionary[String, Tier] = TIERS,
) -> PackedStringArray:
	if not validate_tiers(tiers):
		return PackedStringArray()
	var items := PackedStringArray()
	for tier: Tier in [Tier.WEAK, Tier.MEDIUM, Tier.STRONG]:
		var candidates := PackedStringArray()
		for item: String in tiers:
			if tiers[item] == tier:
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
			for item: String in tiers:
				if item not in items:
					excluded.append(item)
			if not excluded.is_empty():
				var replacement := excluded[rng.randi_range(0, excluded.size() - 1)]
				var start := 2 * (int(tiers[replacement]) - 1)
				items[start + rng.randi_range(0, 1)] = replacement
	return items


static func sample_error(samples: Dictionary) -> String:
	var counts := [0, 0, 0, 0]
	for id: Variant in samples:
		if not id is String or id not in DuelItems.SAMPLE_IDS:
			return "%s 未登记为样品" % str(id)
		var entry: Variant = samples[id]
		if not entry is Dictionary or not entry.has("tier"):
			return "%s 缺少档位" % id
		var tier: Variant = entry.tier
		if not tier is int or tier not in [Tier.WEAK, Tier.MEDIUM, Tier.STRONG]:
			return "%s 档位无效" % id
		counts[tier] += 1
		if counts[tier] > 2:
			return "%s 超出同档两个桌面位置" % id
		var poses: Variant = entry.get("poses")
		if not (poses is PackedStringArray or poses is Array) or poses.is_empty():
			return "%s 缺少姿态白名单" % id
		var seen := PackedStringArray()
		for pose: Variant in poses:
			if not pose is String or pose in seen or DuelItems.sample_fixture(id, pose) == null:
				return "%s 姿态无效或重复 %s" % [id, str(pose)]
			seen.append(pose)
	return ""


static func accepts_fixtures(fixtures: Dictionary[String, PackedStringArray]) -> bool:
	if fixtures.size() != DuelItems.PLAYABLE_IDS.size():
		var approved := DuelItems.approved_samples()
		if fixtures.size() != DuelItems.PLAYABLE_IDS.size() + approved.size():
			return false
		for id: String in approved:
			if not fixtures.has(id) or fixtures[id] != approved[id]:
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
