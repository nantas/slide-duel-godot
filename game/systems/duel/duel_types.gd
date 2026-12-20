class_name DuelTypes
extends RefCounted


class TelemetrySample extends RefCounted:
	var s: float
	var hit_wall: bool
	var valid_part_count: int
	var leading_part_id: String
	var anchor_world: Vector3
	var anomaly: bool


	static func from_dict(raw: Dictionary) -> TelemetrySample:
		if (
			raw.is_empty() or not raw.has("s") or not raw.has("valid_part_count")
			or not raw.has("anchor_world") or not (raw.s is float or raw.s is int)
			or not raw.valid_part_count is int or not raw.anchor_world is Vector3
		):
			return null
		var sample := TelemetrySample.new()
		sample.s = float(raw.s)
		sample.hit_wall = bool(raw.get("hit_wall", false))
		sample.valid_part_count = raw.valid_part_count
		sample.leading_part_id = str(raw.get("leading_part_id", ""))
		sample.anchor_world = raw.anchor_world
		sample.anomaly = bool(raw.get("anomaly", false))
		return sample


class WinrateTable extends RefCounted:
	var ok: bool
	var error: String
	var rates: Dictionary[String, float] = { }


	func rate(player_id: String, ai_id: String) -> float:
		return rates.get(player_id + "__" + ai_id, -1.0)


class MatchView extends RefCounted:
	var phase: int
	var is_rematch: bool
	var initial_pool: PackedStringArray
	var match_id: int
	var round_number: int
	var attempt: int
	var nickname: String
	var ai_status: int
	var ai_test_item: String
	var player_remaining: PackedStringArray
	var ai_remaining: PackedStringArray
	var player_score: int
	var ai_score: int
	var revealed: Dictionary[String, String]
	var round_result: Dictionary
	var history: Array[Dictionary]
	var match_winner: int


	static func from_dict(raw: Dictionary) -> MatchView:
		var view := MatchView.new()
		view.phase = int(raw.get("phase", 0))
		view.is_rematch = bool(raw.get("is_rematch", false))
		view.initial_pool = PackedStringArray(raw.get("initial_pool", PackedStringArray()))
		view.match_id = int(raw.get("match_id", 0))
		view.round_number = int(raw.get("round_number", 1))
		view.attempt = int(raw.get("attempt", 0))
		view.nickname = str(raw.get("nickname", ""))
		view.ai_status = int(raw.get("ai_status", 0))
		view.ai_test_item = str(raw.get("ai_test_item", ""))
		view.player_remaining = PackedStringArray(raw.get("player_remaining", PackedStringArray()))
		view.ai_remaining = PackedStringArray(raw.get("ai_remaining", PackedStringArray()))
		view.player_score = int(raw.get("player_score", 0))
		view.ai_score = int(raw.get("ai_score", 0))
		view.revealed = raw.get("revealed", { }).duplicate()
		view.round_result = raw.get("round_result", { }).duplicate(true)
		view.history = raw.get("history", []).duplicate(true)
		view.match_winner = int(raw.get("match_winner", 0))
		return view


	func to_dict() -> Dictionary:
		return {
			"phase": phase,
			"is_rematch": is_rematch,
			"initial_pool": initial_pool.duplicate(),
			"match_id": match_id,
			"round_number": round_number,
			"attempt": attempt,
			"nickname": nickname,
			"ai_status": ai_status,
			"ai_test_item": ai_test_item,
			"player_remaining": player_remaining.duplicate(),
			"ai_remaining": ai_remaining.duplicate(),
			"player_score": player_score,
			"ai_score": ai_score,
			"revealed": revealed.duplicate(),
			"round_result": round_result.duplicate(true),
			"history": history.duplicate(true),
			"match_winner": match_winner,
		}


class BubbleSpec extends RefCounted:
	var priority: int
	var text: String
	var icon: String


	func is_empty() -> bool:
		return priority == 0 and text.is_empty() and icon.is_empty()


	func to_dict() -> Dictionary:
		return { "priority": priority, "text": text, "icon": icon }
