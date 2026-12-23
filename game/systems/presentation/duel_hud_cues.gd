class_name DuelHudCues
extends RefCounted

const CLOCK_EPSILON := 1e-9
const TIP_SECONDS := 11.0
const START_LIGHT_COUNT := 3
const START_LIGHT_PULSE := 0.24
const WALL_CUE_DURATION := 1.4
const RESULT_VERDICT_BEAT := 0.0
const RESULT_WALL_BEAT := 0.32
const RESULT_UPSET_DIRECT_BEAT := 0.32
const RESULT_UPSET_AFTER_WALL_BEAT := 0.58
const BEAT_PULSE_DURATION := 0.26
const BEAT_PULSE_PEAK := 0.12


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


static func start_lights_lit(seconds: float) -> int:
	var tick := countdown_tick(seconds)
	if tick <= 0 or tick > START_LIGHT_COUNT:
		return 0
	return START_LIGHT_COUNT + 1 - tick


static func start_light_pulse(seconds: float, reduced_motion: bool) -> float:
	if reduced_motion or start_lights_lit(seconds) == 0:
		return 0.0
	var age := float(countdown_tick(seconds)) - maxf(seconds, 0.0)
	if age < 0.0 or age >= START_LIGHT_PULSE:
		return 0.0
	return clampf(1.0 - age / START_LIGHT_PULSE, 0.0, 1.0)


static func beat_scale(clock: float, beat: float, reduced_motion: bool) -> float:
	if reduced_motion or not is_finite(clock) or clock < beat:
		return 1.0
	var age := clock - beat
	if age >= BEAT_PULSE_DURATION:
		return 1.0
	return 1.0 + BEAT_PULSE_PEAK * sin(PI * age / BEAT_PULSE_DURATION)


static func has_round_winner(result: Dictionary) -> bool:
	return (
		not result.get("exact_tie", false)
		and int(result.get("winner", DuelMatch.Side.NONE)) != DuelMatch.Side.NONE
	)


static func winner_color(result: Dictionary) -> Color:
	if not has_round_winner(result):
		return DuelVisuals.TIE
	return (
		DuelVisuals.SKY
		if int(result.get("winner", DuelMatch.Side.NONE)) == DuelMatch.Side.PLAYER
		else DuelVisuals.ORANGE
	)
