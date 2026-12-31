extends RefCounted

## Session controller: wraps RikkaGame and drives human/AI seats, hot-seat
## handoff privacy, action log, round history and simulations.
## Node-free so it can be unit-tested headless and reused by the UI.

const Game = preload("res://scripts/game.gd")
const Rules = preload("res://scripts/rules.gd")
const AIPlayer = preload("res://scripts/ai.gd")

var game
var log: Array = []
var history: Array = []
var human_count := 0
var handoff_pending := false
var handoff_player := -1

var _ai_rng := RandomNumberGenerator.new()

func _init(seat_configs: Array, seed_value: int = -1) -> void:
	game = Game.new(seat_configs, seed_value)
	log = []
	history = []
	handoff_pending = false
	handoff_player = -1
	if not game.valid:
		return
	human_count = 0
	for p in game.players_count():
		if game.is_human(p):
			human_count += 1
	if seed_value >= 0:
		_ai_rng.seed = int(seed_value) * 2654435761 + 12345
	else:
		_ai_rng.randomize()
	_log("第 %d 轮开始｜庄家：%s" % [game.round_number, seat_name(game.start_player)])
	_prepare_handoff()

# --- queries ---

func seat_name(p: int) -> String:
	return str(game.seats[p].name)

func current_player() -> int:
	return game.turn_player

func is_hotseat() -> bool:
	return human_count >= 2

func needs_handoff() -> bool:
	return handoff_pending

func handoff_name() -> String:
	return seat_name(handoff_player) if handoff_pending else ""

func is_game_over() -> bool:
	return game.game_over

## True when the current player is a human seat, it is their turn and no
## handoff screen is blocking the hand.
func can_human_act() -> bool:
	if not game.valid or handoff_pending:
		return false
	if game.phase == Game.Phase.ROUND_OVER:
		return false
	return game.is_human(game.turn_player)

## Hands visible to the shared screen right now. Only the active human seat's
## hand is ever returned; AI seats, other human seats and the settlement phase
## return an empty array.
func visible_hand(p: int) -> Array:
	if not game.valid:
		return []
	if not game.is_human(p):
		return []
	if p != game.turn_player:
		return []
	if game.phase == Game.Phase.ROUND_OVER:
		return []
	if handoff_pending:
		return []
	return game.hands[p].duplicate()

# --- hot-seat handoff ---

func acknowledge_handoff() -> bool:
	if not handoff_pending:
		return false
	handoff_pending = false
	handoff_player = -1
	return true

func _prepare_handoff() -> void:
	handoff_pending = false
	handoff_player = -1
	if not game.valid:
		return
	if game.phase == Game.Phase.ROUND_OVER:
		return
	if game.is_human(game.turn_player) and human_count >= 2:
		handoff_pending = true
		handoff_player = game.turn_player

# --- human actions ---

func human_draw_from_stock():
	if not can_human_act() or not game.is_awaiting_draw():
		return null
	var tile = game.draw_from_stock()
	if tile == null:
		return null
	_log("%s 从牌堆摸牌" % seat_name(game.turn_player))
	return tile

func human_draw_from_discard(tile_id: int):
	if not can_human_act() or not game.is_awaiting_draw():
		return null
	var tile = game.draw_from_discard(tile_id)
	if tile == null:
		return null
	_log("%s 取走场上的 %s" % [seat_name(game.turn_player), _tile_text(tile)])
	return tile

func human_flip(tile_id: int) -> bool:
	if not can_human_act():
		return false
	if game.phase != Game.Phase.TURN_START and game.phase != Game.Phase.DECIDE:
		return false
	return game.flip_tile(tile_id)

## Moves one of the active human player's tiles to a new index. Private
## arrangement: nothing is written to the action log.
func human_move_tile(tile_id: int, to_index: int) -> bool:
	if not can_human_act():
		return false
	return game.move_hand_tile(game.turn_player, tile_id, to_index)

## Moves the given tile by delta positions (-1 left, +1 right). Returns true
## when the tile's position actually changed.
func human_move_tile_by(tile_id: int, delta: int) -> bool:
	if not can_human_act():
		return false
	var hand: Array = game.hands[game.turn_player]
	var idx := -1
	for i in range(hand.size()):
		if int(hand[i].id) == tile_id:
			idx = i
			break
	if idx < 0:
		return false
	var target := clampi(idx + delta, 0, hand.size() - 1)
	if target == idx:
		return false
	return game.move_hand_tile(game.turn_player, tile_id, target)

## Sorts the active human player's hand (private arrangement, not logged).
func human_sort_hand() -> bool:
	if not can_human_act():
		return false
	return game.sort_hand(game.turn_player)

func human_discard(tile_id: int) -> bool:
	if not can_human_act() or not game.is_awaiting_action():
		return false
	var p = game.turn_player
	if not game.discard(tile_id):
		return false
	_log("%s 打出 %s" % [seat_name(p), _tile_text(game.discards[game.discards.size() - 1])])
	_prepare_handoff()
	return true

func human_declare_win() -> bool:
	if not can_human_act() or not game.is_awaiting_action():
		return false
	if not game.declare_win():
		return false
	_handle_win_results()
	_prepare_handoff()
	return true

# --- AI actions ---

## Plays one complete turn for the AI seat currently on turn.
## Returns false when it is not an AI seat's active turn.
func step_ai_turn() -> bool:
	if not game.valid:
		return false
	if game.phase == Game.Phase.ROUND_OVER:
		return false
	if game.is_human(game.turn_player):
		return false
	var p = game.turn_player
	var level = game.ai_level(p)
	if game.is_awaiting_draw():
		var decision = AIPlayer.choose_draw(game, p, level, _ai_rng)
		var source = str(decision.get("source", "stock"))
		var requested_id = int(decision.get("tile_id", -1))
		var drawn = null
		if source == "discard":
			drawn = game.draw_from_discard(requested_id)
		if drawn == null:
			source = "stock"
			drawn = game.draw_from_stock()
		if drawn == null and not game.discards.is_empty():
			source = "discard"
			drawn = game.draw_from_discard(game.discards[0].id)
		if drawn == null:
			return false
		if source == "discard":
			_log("%s 取走场上的 %s" % [seat_name(p), _tile_text(drawn)])
		else:
			_log("%s 从牌堆摸牌" % seat_name(p))
	if game.phase == Game.Phase.DECIDE:
		var action = AIPlayer.choose_action(game, p, level, _ai_rng)
		var action_name = str(action.get("action", "discard"))
		if action_name == "win" and game.can_declare_win() and game.declare_win():
			_handle_win_results()
		else:
			var discarded = game.discard(int(action.get("tile_id", -1)))
			if not discarded:
				var hand: Array = game.hands[p]
				if hand.size() > 0:
					discarded = game.discard(hand[hand.size() - 1].id)
			if discarded:
				_log("%s 打出 %s" % [seat_name(p), _tile_text(game.discards[game.discards.size() - 1])])
	_prepare_handoff()
	return true

## Plays consecutive AI turns until a human turn or the end of the round.
## Returns the number of AI turns played.
func run_ai() -> int:
	var count = 0
	var guard = 0
	while game.valid and game.phase != Game.Phase.ROUND_OVER and not game.is_human(game.turn_player):
		if not step_ai_turn():
			break
		count += 1
		guard += 1
		if guard > 2000:
			break
	return count

## Starts the next round after settlement. Returns false when the current
## round is not over, the game is over, or the game is invalid.
func next_round() -> bool:
	if not game.valid:
		return false
	if not game.next_round():
		return false
	_log("第 %d 轮开始｜庄家：%s" % [game.round_number, seat_name(game.start_player)])
	_prepare_handoff()
	return true

## Headless self-play for all-AI games: plays rounds until the game is over.
## Returns true when the game finished. Returns false if a human seat is on
## turn (cannot be simulated) or the guard runs out.
func simulate_game(max_turns: int = 20000) -> bool:
	if not game.valid:
		return false
	var guard = 0
	while not game.game_over and guard < max_turns:
		if game.phase == Game.Phase.ROUND_OVER:
			if not next_round():
				break
			continue
		if game.is_human(game.turn_player):
			return false
		if not step_ai_turn():
			break
		guard += 1
	return game.game_over

# --- internals ---

func _log(message: String) -> void:
	log.append(message)

func _tile_text(tile) -> String:
	var s = "[%d|%d]" % [tile.top, tile.bottom]
	if tile.is_star():
		s += "★"
	return s

func _handle_win_results() -> void:
	var res: Dictionary = game.round_result
	history.append(res)
	var wr: Dictionary = res.winner_result
	_log("%s 和了！%s：基础 %d 分 + ★%d = %d 分" % [
		seat_name(res.winner), wr.display_name, wr.base_points, wr.star_count, wr.total_points,
	])
	for entry in res.incidental:
		var r: Dictionary = entry.result
		_log("%s ついでに完成：%s：基础 %d 分 + ★%d = %d 分" % [
			seat_name(entry.player), r.display_name, r.base_points, r.star_count, r.total_points,
		])
	var gained_parts := []
	var score_parts := []
	for i in game.players_count():
		gained_parts.append("%s +%d" % [seat_name(i), res.gained[i]])
		score_parts.append("%s %d" % [seat_name(i), game.scores[i]])
	_log("本轮得分：%s｜总分：%s" % ["，".join(gained_parts), "，".join(score_parts)])
	if game.game_over:
		if game.champions.size() > 1:
			var names := []
			for c in game.champions:
				names.append(seat_name(c))
			_log("对局结束：并列冠军 %s" % "、".join(names))
		else:
			_log("对局结束：%s 获胜！" % seat_name(game.champions[0]))
