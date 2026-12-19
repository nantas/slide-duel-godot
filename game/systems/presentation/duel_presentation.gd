class_name DuelPresentation
extends DuelOpponentPersona

const PHASE := DuelMatch.Phase
const SIDE := DuelMatch.Side


static func vs_timeline(rematch: bool) -> Dictionary:
	var timings := [1200, 250, 450, 200, 450] if rematch else [2200, 400, 550, 250, 600]
	return {
		"duration": 4.0 if rematch else 8.0,
		"roll": timings[0],
		"hold": timings[1],
		"move": timings[2],
		"reveal_delay": timings[3],
		"fadeout": timings[4],
	}


static func derive_emotion(
	view: Dictionary,
	player: bool,
	seconds: float,
	confirmed: bool = false,
	winrate: float = -1.0,
	ai_hit_wall: bool = false,
	confused: bool = false,
) -> String:
	match view.phase:
		PHASE.TABLETOP, PHASE.CONFIRM:
			var ready: bool = confirmed if player else view.ai_status == Status.READY
			if ready:
				return "smug"
			if confused:
				return "confused"
			if seconds >= 16.0:
				return "sweating"
			if seconds >= 8.0:
				return "thinking"
		PHASE.REVEAL, PHASE.PREPARE:
			if winrate >= 0.0 and winrate <= 0.3:
				return "shocked"
		PHASE.RACING:
			if not player and ai_hit_wall:
				return "shocked"
		PHASE.ROUND_RESULT, PHASE.SAME_CELL, PHASE.MATCH_RESULT:
			var winner: int = view.match_winner
			if view.phase != PHASE.MATCH_RESULT:
				winner = view.round_result.winner
			if winner != SIDE.NONE:
				return "victory" if (winner == SIDE.PLAYER) == player else "defeat"
	return "calm"


static func derive_bubble(
	view: Dictionary,
	seconds: float,
	event_age: float = INF,
	ai_winrate: float = -1.0,
) -> Dictionary:
	# 不会读取玩家待定选择或 AI 暗选。
	match view.phase:
		PHASE.REVEAL, PHASE.PREPARE:
			var item := DuelItems.get_item(view.revealed.ai)
			var shock := event_age < 1.2 and ai_winrate >= 0.0 and ai_winrate <= 0.3
			return {
				"priority": 1,
				"text": "对手本轮：" + item.display_name,
				"icon": "?!" if shock else "",
			}
		PHASE.TABLETOP, PHASE.CONFIRM:
			if view.ai_status == Status.READY:
				return { "priority": 2, "text": "已就绪" }
			if view.ai_status in [Status.TESTING, Status.TESTED]:
				var verb := "试玩" if view.ai_status == Status.TESTING else "试过"
				var item := DuelItems.get_item(view.ai_test_item)
				return { "priority": 2, "text": verb + " · " + item.display_name }
			match derive_emotion(view, false, seconds):
				"thinking":
					return { "priority": 3, "text": "…？" }
				"sweating":
					return { "priority": 3, "text": "汗…" }
		PHASE.RACING:
			if event_age < 1.4:
				return { "priority": 3, "text": "?!" }
		PHASE.ROUND_RESULT:
			if not view.round_result.exact_tie and event_age < 1.6:
				return {
					"priority": 3,
					"text": "★ ★" if view.round_result.winner == SIDE.AI else "晕…",
				}
	return { }
