class_name DuelHudCues
extends RefCounted

const CLOCK_EPSILON := 1e-9
const TIP_SECONDS := 11.0


static func matchup_rates(table: Dictionary, player: String, ai: String) -> Vector2i:
	var invalid := Vector2i(-1, -1)
	if table.is_empty() or not DuelItems.can_simulate(player) or not DuelItems.can_simulate(ai):
		return invalid
	var probability: Variant = table.get(player + "__" + ai)
	if not probability is float and not probability is int:
		return invalid
	if not is_finite(probability) or probability < 0 or probability > 1:
		return invalid
	if player == ai:
		return Vector2i(50, 50)
	if probability > 0.5:
		var opponent := roundi(100.0 - probability * 100.0)
		return Vector2i(100 - opponent, opponent)
	var percentage := roundi(probability * 100.0)
	return Vector2i(percentage, 100 - percentage)


static func vs_timeline(is_rematch: bool) -> Dictionary:
	return DuelPresentation.vs_timeline(is_rematch)


static func opening_shot(seconds: float, is_rematch: bool) -> Dictionary:
	return DuelPresentation.opening_shot(seconds, is_rematch)


static func countdown_tick(seconds: float) -> int:
	return ceili(maxf(seconds, 0.0))


static func next_tip(tip_index: int, tip_time: float, manual: bool, tip_count: int) -> Dictionary:
	var completed := tip_index
	var next := mini(tip_index + 1, tip_count)
	var remaining := 0.0 if manual else maxf(0.0, tip_time - TIP_SECONDS)
	return { "index": next, "time": remaining, "completed": completed }


static func reached(seconds: float, duration: float) -> bool:
	return seconds + CLOCK_EPSILON >= duration
