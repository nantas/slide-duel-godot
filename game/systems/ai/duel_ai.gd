class_name DuelAi
extends RefCounted

enum Personality {
	CONSERVATIVE,
	AGGRESSIVE,
	BALANCED,
	TILT_AGGRESSIVE,
	INERTIA,
	REVERSE,
}

const TIER := DuelPool.Tier
const VOLATILE_IDS: Array[String] = [
	"mug",
	"book",
	"rubber_ball",
	"penguin_tumbler",
	"piggy_bank",
	"hotdog",
	"nunchaku",
]

var _personality: Personality


func _init(personality: Personality) -> void:
	_personality = personality


func predicts() -> bool:
	return _personality in [Personality.INERTIA, Personality.REVERSE]


func choose(
	remaining: PackedStringArray,
	player_score: int,
	ai_score: int,
	last_tier: DuelPool.Tier,
	rng: RandomNumberGenerator,
	tiers: Dictionary[String, DuelPool.Tier] = DuelPool.TIERS,
) -> String:
	if remaining.is_empty():
		return ""
	var weights := PackedFloat32Array()
	for item: String in remaining:
		if not tiers.has(item) or tiers[item] not in [TIER.WEAK, TIER.MEDIUM, TIER.STRONG]:
			return ""
		weights.append(weight(item, player_score, ai_score, last_tier, tiers))
	return remaining[rng.rand_weighted(weights)]


func weight(
	item: String,
	player_score: int,
	ai_score: int,
	last_tier: DuelPool.Tier,
	tiers: Dictionary[String, DuelPool.Tier] = DuelPool.TIERS,
) -> float:
	if not tiers.has(item):
		return 0.0
	var tier := tiers[item]
	if player_score == 2 and ai_score == 2:
		return { TIER.WEAK: 1.0, TIER.MEDIUM: 1.3, TIER.STRONG: 1.6 }[tier]

	var volatile := item in VOLATILE_IDS
	var value := _base_weight(tier, volatile)
	if tier == TIER.STRONG:
		if ai_score > player_score:
			value *= 1.4 if _personality == Personality.AGGRESSIVE else 0.6
		elif ai_score < player_score:
			value *= 1.5
			if _personality == Personality.TILT_AGGRESSIVE:
				value *= 2.5
	if ai_score == 2:
		value *= 0.4 if volatile else 1.4
	if player_score == 2:
		if tier == TIER.WEAK:
			value *= 0.5
		value *= 0.6 if volatile else 1.4
	if predicts() and last_tier != TIER.NONE:
		value *= _response(tier, volatile, last_tier, ai_score - player_score, player_score == 2)
	return value


func _base_weight(tier: DuelPool.Tier, volatile: bool) -> float:
	match _personality:
		Personality.CONSERVATIVE:
			if tier == TIER.STRONG:
				return 0.4 if volatile else 0.6
			if tier == TIER.MEDIUM:
				return 1.1 if volatile else 1.3
			return 1.6
		Personality.AGGRESSIVE:
			return { TIER.WEAK: 0.7, TIER.MEDIUM: 1.0, TIER.STRONG: 1.8 }[tier]
		Personality.TILT_AGGRESSIVE:
			if tier == TIER.STRONG:
				return 0.5 if volatile else 0.7
			if tier == TIER.MEDIUM:
				return 1.0 if volatile else 1.2
			return 1.5
	return 1.0


func _response(
	tier: DuelPool.Tier,
	volatile: bool,
	last_tier: DuelPool.Tier,
	lead: int,
	player_match_point: bool,
) -> float:
	var must_win := lead < 0 or player_match_point
	var prediction := last_tier
	if _personality == Personality.REVERSE:
		if last_tier == TIER.WEAK:
			prediction = TIER.STRONG
		elif last_tier == TIER.STRONG:
			prediction = TIER.WEAK
	match prediction:
		TIER.WEAK:
			return { TIER.WEAK: 1.4, TIER.MEDIUM: 1.6, TIER.STRONG: 1.0 }[tier]
		TIER.MEDIUM:
			if tier == TIER.STRONG:
				return 1.8 if must_win else 1.2
			if tier == TIER.MEDIUM:
				return 1.5
		TIER.STRONG:
			if must_win:
				if tier == TIER.STRONG:
					return 1.8
				if tier == TIER.MEDIUM and not volatile:
					return 1.3
			elif lead > 0 and tier == TIER.WEAK:
				return 1.5
	return 1.0
