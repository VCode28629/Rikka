extends RefCounted

## Tests for the session controller: human/AI seat driving, hot-seat handoff
## privacy, action log, round results and full-game simulations for 2-5 players.

const Tile = preload("res://scripts/tile.gd")
const Rules = preload("res://scripts/rules.gd")
const Game = preload("res://scripts/game.gd")
const Controller = preload("res://scripts/game_controller.gd")

func _configs(kinds: Array) -> Array:
	var out := []
	for i in kinds.size():
		var k: String = kinds[i]
		if k == "human":
			out.append({"name": "玩家%d" % (i + 1), "type": "human"})
		else:
			out.append({"name": "AI %d" % (i + 1), "type": "ai", "ai_level": k})
	return out

func _ctrl_with_sp(kinds: Array, want_sp: int):
	for seed_value in range(1, 2000):
		var c = Controller.new(_configs(kinds), seed_value)
		if c.game.valid and c.game.start_player == want_sp:
			return c
	return null

func _rikka_hand(base_id: int = 600) -> Array:
	var pairs = [[1, 4], [2, 4], [3, 4], [4, 4], [5, 4], [6, 4]]
	var out := []
	for i in pairs.size():
		out.append(Tile.new(base_id + i, pairs[i][0], pairs[i][1]))
	return out

func _no_yaku_hand(base_id: int = 800) -> Array:
	var pairs = [[1, 1], [3, 3], [5, 5], [2, 4], [2, 6], [4, 6]]
	var out := []
	for i in pairs.size():
		out.append(Tile.new(base_id + i, pairs[i][0], pairs[i][1]))
	return out

func _joined_log(c) -> String:
	return "\n".join(c.log)

func run(t) -> void:
	t.suite("controller visibility and hot-seat")
	t.test("single human against AI: own hand visible on turn, AI hand never visible", _test_visibility_single_human)
	t.test("two humans hot-seat: handoff is required before the hand becomes visible", _test_hotseat_handoff)
	t.test("three seats with two humans: hot-seat handoff passes from human to human around AI", _test_hotseat_around_ai)
	t.test("acknowledge_handoff without a pending handoff returns false", _test_ack_without_pending)

	t.suite("human actions through controller")
	t.test("human draw, flip and discard update state, log and turn", _test_human_turn_flow)
	t.test("human actions are rejected when it is not their turn", _test_human_actions_rejected)
	t.test("human cannot declare a win without a yaku and can then discard", _test_human_declare_invalid)
	t.test("human declares a win, results are logged and recorded, then next round starts", _test_human_win_and_next_round)
	t.test("next_round is rejected before a round ends", _test_next_round_rejected)

	t.suite("hand arrangement")
	t.test("human can move and sort hand tiles on their turn without logging", _test_controller_hand_arrangement)
	t.test("hand arrangement is rejected when not on the human's active turn", _test_controller_arrangement_rejected)

	t.suite("AI-only simulations")
	t.test("all-AI games finish for 2 to 5 players with consistent history", _test_all_ai_games_finish)
	t.test("fixed seed makes a simulated game reproducible", _test_simulation_reproducible)

	t.suite("mixed human/AI full games")
	t.test("mixed 2-5 player games with scripted human policy finish and respect privacy", _test_mixed_games_finish)

# --- visibility and hot-seat ---

func _test_visibility_single_human(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_ne(c, null)
	tc.assert_eq(c.game.start_player, 0)
	tc.assert_false(c.needs_handoff())
	tc.assert_true(c.can_human_act())
	tc.assert_eq(c.visible_hand(0).size(), 5)
	tc.assert_eq(c.visible_hand(1).size(), 0, "AI hand is never visible")
	tc.assert_false(c.game.is_human(1))
	tc.assert_false(c.is_hotseat())

func _test_hotseat_handoff(tc) -> void:
	var c = _ctrl_with_sp(["human", "human"], 0)
	tc.assert_ne(c, null)
	tc.assert_true(c.is_hotseat())
	tc.assert_true(c.needs_handoff())
	tc.assert_eq(c.handoff_name(), "玩家1")
	tc.assert_eq(c.visible_hand(0).size(), 0, "hand hidden behind handoff screen")
	tc.assert_eq(c.visible_hand(1).size(), 0)
	tc.assert_false(c.can_human_act())
	tc.assert_eq(c.human_draw_from_stock(), null, "cannot act before acknowledging handoff")
	tc.assert_true(c.acknowledge_handoff())
	tc.assert_false(c.needs_handoff())
	tc.assert_true(c.can_human_act())
	tc.assert_eq(c.visible_hand(0).size(), 5)
	tc.assert_eq(c.visible_hand(1).size(), 0, "other human's hand stays hidden")
	tc.assert_true(c.human_draw_from_stock() != null)
	tc.assert_eq(c.visible_hand(0).size(), 6)
	var p0 = c.game.turn_player
	tc.assert_true(c.human_discard(c.game.hands[p0][0].id))
	# Turn passes to the second human: handoff again, nothing visible.
	tc.assert_eq(c.game.turn_player, 1)
	tc.assert_true(c.needs_handoff())
	tc.assert_eq(c.handoff_name(), "玩家2")
	tc.assert_eq(c.visible_hand(1).size(), 0)
	tc.assert_eq(c.visible_hand(0).size(), 0)
	tc.assert_false(c.can_human_act())
	tc.assert_true(c.acknowledge_handoff())
	tc.assert_eq(c.visible_hand(1).size(), 5)
	tc.assert_eq(c.visible_hand(0).size(), 0)
	tc.assert_true(c.can_human_act())

func _test_hotseat_around_ai(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal", "human"], 0)
	tc.assert_ne(c, null)
	tc.assert_true(c.needs_handoff())
	tc.assert_true(c.acknowledge_handoff())
	tc.assert_true(c.human_draw_from_stock() != null)
	tc.assert_true(c.human_discard(c.game.hands[0][0].id))
	# Seat 1 is AI; controller.run_ai plays until the next human or round end.
	tc.assert_eq(c.game.turn_player, 1)
	tc.assert_false(c.needs_handoff())
	tc.assert_eq(c.visible_hand(0).size(), 0)
	tc.assert_eq(c.visible_hand(1).size(), 0, "AI hand hidden while thinking")
	tc.assert_eq(c.visible_hand(2).size(), 0)
	var played = c.run_ai()
	tc.assert_true(played >= 1, "AI turn was played")
	if c.game.is_round_over():
		# Extremely unlikely with the fixed seed, but keep the test honest.
		tc.assert_true(c.history.size() >= 1)
		return
	tc.assert_eq(c.game.turn_player, 2, "stopped at the next human")
	tc.assert_eq(c.run_ai(), 0, "run_ai does nothing on a human turn")
	tc.assert_true(c.needs_handoff())
	tc.assert_eq(c.handoff_name(), "玩家3")
	tc.assert_eq(c.visible_hand(2).size(), 0)
	tc.assert_eq(c.visible_hand(0).size(), 0)
	tc.assert_true(c.acknowledge_handoff())
	tc.assert_eq(c.visible_hand(2).size(), 5)
	tc.assert_eq(c.visible_hand(0).size(), 0)
	tc.assert_eq(c.visible_hand(1).size(), 0)
	tc.assert_true(c.can_human_act())

func _test_ack_without_pending(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_ne(c, null)
	tc.assert_false(c.acknowledge_handoff())
	tc.assert_true(c.can_human_act())

# --- human actions ---

func _test_human_turn_flow(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_ne(c, null)
	var log_before = c.log.size()
	var tile = c.human_draw_from_stock()
	tc.assert_ne(tile, null)
	tc.assert_eq(c.game.hands[0].size(), 6)
	tc.assert_eq(c.visible_hand(0).size(), 6)
	tc.assert_true(c.log.size() > log_before, "draw is logged")
	tc.assert_contains(_joined_log(c), "摸牌")
	var tile_id = c.game.hands[0][0].id
	var old_top = c.game.hands[0][0].top
	var old_bottom = c.game.hands[0][0].bottom
	tc.assert_true(c.human_flip(tile_id))
	tc.assert_eq(c.game.hands[0][0].top, old_bottom)
	tc.assert_eq(c.game.hands[0][0].bottom, old_top)
	var discard_id = c.game.hands[0][0].id
	tc.assert_true(c.human_discard(discard_id))
	tc.assert_eq(c.game.discards[0].id, discard_id)
	tc.assert_eq(c.game.turn_player, 1)
	tc.assert_eq(c.visible_hand(0).size(), 0)
	var joined = _joined_log(c)
	tc.assert_contains(joined, "打出")
	tc.assert_contains(joined, c.seat_name(0))
	var count = c.run_ai()
	tc.assert_true(count >= 1)
	if not c.game.is_round_over():
		tc.assert_eq(c.game.turn_player, 0)
		tc.assert_true(c.can_human_act())
		tc.assert_eq(c.visible_hand(0).size(), 5)
		tc.assert_contains(_joined_log(c), c.seat_name(1))

func _test_human_actions_rejected(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_ne(c, null)
	tc.assert_true(c.human_draw_from_stock() != null)
	tc.assert_true(c.human_discard(c.game.hands[0][0].id))
	# Now it is the AI's turn.
	tc.assert_eq(c.game.turn_player, 1)
	tc.assert_false(c.can_human_act())
	tc.assert_eq(c.human_draw_from_stock(), null)
	tc.assert_eq(c.human_draw_from_discard(c.game.discards[0].id), null)
	tc.assert_false(c.human_flip(c.game.hands[1][0].id))
	tc.assert_false(c.human_discard(c.game.hands[1][0].id))
	tc.assert_false(c.human_declare_win())
	tc.assert_true(c.game.is_awaiting_draw(), "no human action changed the AI turn")

func _test_human_declare_invalid(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_ne(c, null)
	tc.assert_true(c.human_draw_from_stock() != null)
	c.game.hands[0] = _no_yaku_hand(800)
	tc.assert_false(c.human_declare_win())
	tc.assert_true(c.game.is_awaiting_action())
	tc.assert_eq(c.history.size(), 0)
	var discard_id = c.game.hands[0][0].id
	tc.assert_true(c.human_discard(discard_id), "can discard after failing to win")

func _test_human_win_and_next_round(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_ne(c, null)
	tc.assert_true(c.human_draw_from_stock() != null)
	c.game.hands[0] = _rikka_hand(600)
	tc.assert_true(c.human_declare_win())
	tc.assert_true(c.game.is_round_over())
	tc.assert_eq(c.history.size(), 1)
	tc.assert_eq(c.history[0].winner, 0)
	tc.assert_eq(c.history[0].winner_result.yaku, Rules.YAKU_RIKKA)
	tc.assert_eq(c.history[0].winner_result.total_points, 7)
	tc.assert_eq(c.game.scores, [7, 0])
	tc.assert_eq(c.visible_hand(0).size(), 0, "hands hidden during settlement")
	tc.assert_false(c.can_human_act())
	var joined = _joined_log(c)
	tc.assert_contains(joined, "第 1 轮")
	tc.assert_contains(joined, "六華")
	tc.assert_contains(joined, "和了")
	tc.assert_contains(joined, "基础 6 分")
	tc.assert_contains(joined, "★1")
	tc.assert_contains(joined, "本轮得分")
	tc.assert_true(c.next_round())
	tc.assert_eq(c.game.round_number, 2)
	tc.assert_eq(c.game.start_player, 1)
	tc.assert_eq(c.game.turn_player, 1)
	tc.assert_eq(c.game.scores, [7, 0])
	tc.assert_false(c.needs_handoff(), "AI starts round 2, nothing to hand off yet")
	tc.assert_contains(_joined_log(c), "第 2 轮")
	var count = c.run_ai()
	tc.assert_true(count >= 1, "AI seat 1 plays its turn in round 2")
	if not c.game.is_round_over():
		tc.assert_eq(c.game.turn_player, 0)
		tc.assert_true(c.can_human_act())
		tc.assert_eq(c.visible_hand(0).size(), 5)
		tc.assert_contains(_joined_log(c), c.seat_name(1))

func _test_next_round_rejected(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_ne(c, null)
	tc.assert_false(c.next_round(), "round is still running")

# --- hand arrangement ---

func _test_controller_hand_arrangement(tc) -> void:
	var c = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_ne(c, null)
	var log_before = c.log.size()
	var ids := []
	for tile in c.game.hands[0]:
		ids.append(tile.id)
	tc.assert_eq(c.visible_hand(0).size(), 5)
	tc.assert_true(c.human_move_tile_by(ids[4], -1))
	var got := []
	for tile in c.game.hands[0]:
		got.append(tile.id)
	tc.assert_eq(got, [ids[0], ids[1], ids[2], ids[4], ids[3]])
	tc.assert_false(c.human_move_tile_by(ids[0], -1), "cannot move past the left edge")
	tc.assert_true(c.human_move_tile(ids[4], 0))
	tc.assert_eq(c.game.hands[0][0].id, ids[4])
	tc.assert_false(c.human_move_tile(99999, 0), "unknown tile id")
	tc.assert_eq(c.visible_hand(0)[0].id, ids[4], "visible hand follows the new order")
	tc.assert_true(c.human_sort_hand())
	for i in range(1, c.game.hands[0].size()):
		var a = c.game.hands[0][i - 1]
		var b = c.game.hands[0][i]
		var ordered: bool = (a.bottom < b.bottom) or (a.bottom == b.bottom and (a.top < b.top or (a.top == b.top and a.id < b.id)))
		tc.assert_true(ordered, "sorted by bottom, top, id at %d" % i)
	tc.assert_eq(c.log.size(), log_before, "hand arrangement is not logged")
	var tile = c.human_draw_from_stock()
	tc.assert_ne(tile, null)
	tc.assert_eq(c.game.hands[0].size(), 6)
	tc.assert_true(c.human_move_tile(tile.id, 0), "drawn tile can be moved to the front")
	tc.assert_eq(c.game.hands[0][0].id, tile.id)
	tc.assert_eq(c.log.size(), log_before + 1, "only the draw is logged")

func _test_controller_arrangement_rejected(tc) -> void:
	var c = _ctrl_with_sp(["human", "human"], 0)
	tc.assert_ne(c, null)
	tc.assert_true(c.needs_handoff())
	var first_id = c.game.hands[0][0].id
	tc.assert_false(c.human_move_tile_by(first_id, 1), "blocked by the handoff overlay")
	tc.assert_false(c.human_sort_hand(), "blocked by the handoff overlay")
	tc.assert_true(c.acknowledge_handoff())
	tc.assert_true(c.human_sort_hand())
	tc.assert_true(c.human_draw_from_stock() != null)
	var some_id = c.game.hands[0][0].id
	tc.assert_true(c.human_discard(some_id))
	var p1_id = c.game.hands[1][0].id
	tc.assert_false(c.human_move_tile_by(p1_id, 1), "handoff pending for the next human")
	tc.assert_false(c.human_sort_hand())
	var c2 = _ctrl_with_sp(["human", "normal"], 0)
	tc.assert_true(c2.human_draw_from_stock() != null)
	tc.assert_true(c2.human_discard(c2.game.hands[0][0].id))
	tc.assert_false(c2.human_sort_hand(), "AI turn")
	tc.assert_false(c2.human_move_tile(12345, 0), "AI turn")

# --- simulations ---

func _test_all_ai_games_finish(tc) -> void:
	for p in range(2, 6):
		var kinds = []
		for i in p:
			kinds.append("normal")
		var c = Controller.new(_configs(kinds), 2000 + p)
		tc.assert_true(c.game.valid)
		var finished = c.simulate_game(30000)
		tc.assert_true(finished, "all-AI game finishes for %d players" % p)
		tc.assert_true(c.game.game_over)
		tc.assert_true(c.history.size() >= 2, "multiple rounds were played for %d players" % p)
		tc.assert_eq(c.history.size(), c.game.round_number)
		tc.assert_between(c.game.round_number, 2, 2 * p, "round count bounded by two SP cycles")
		var total_gained = 0
		for entry in c.history:
			tc.assert_true(entry.has("winner"))
			tc.assert_true(entry.has("winner_result"))
			tc.assert_true(entry.has("incidental"))
			tc.assert_true(entry.has("gained"))
			for v in entry.gained:
				total_gained += v
		var total_scores = 0
		for s in c.game.scores:
			total_scores += s
		tc.assert_eq(total_scores, total_gained, "score total equals sum of round gains")
		var sp_total = 0
		for count in c.game.sp_counts:
			sp_total += count
		tc.assert_eq(sp_total, c.game.round_number, "each round adds one start-player duty")
		tc.assert_true(c.game.champions.size() >= 1)
		tc.assert_contains(_joined_log(c), "对局结束")
		tc.assert_contains(_joined_log(c), "和了")

func _test_simulation_reproducible(tc) -> void:
	var kinds = ["normal", "normal", "normal", "normal"]
	var a = Controller.new(_configs(kinds), 7777)
	var b = Controller.new(_configs(kinds), 7777)
	tc.assert_true(a.simulate_game(30000))
	tc.assert_true(b.simulate_game(30000))
	tc.assert_eq(a.game.scores, b.game.scores)
	tc.assert_eq(a.game.round_number, b.game.round_number)
	tc.assert_eq(a.game.champions, b.game.champions)
	tc.assert_eq(a.log, b.log, "logs are identical for the same seed")
	tc.assert_eq(a.history.size(), b.history.size())
	for i in a.history.size():
		tc.assert_eq(a.history[i].winner, b.history[i].winner)
		tc.assert_eq(a.history[i].gained, b.history[i].gained)

## Scripted human policy: draw from stock (or face-up when stock is empty);
## declare a win when possible, otherwise discard the last tile.
## Returns a result dictionary instead of asserting so tests can inspect it.
func _play_mixed(kinds: Array, seed_value: int):
	var c = Controller.new(_configs(kinds), seed_value)
	var expect_hotseat = c.is_hotseat()
	var guard = 0
	var human_turns = 0
	var privacy_violations = 0
	while not c.game.game_over and guard < 4000:
		guard += 1
		c.run_ai()
		if c.game.game_over:
			break
		if c.game.is_round_over():
			if not c.next_round():
				break
			continue
		var p = c.game.turn_player
		if not c.game.is_human(p):
			return {"ok": false, "reason": "AI seat did not act", "controller": c}
		if expect_hotseat:
			if not c.needs_handoff():
				return {"ok": false, "reason": "missing handoff for human turn", "controller": c}
			for q in kinds.size():
				if c.visible_hand(q).size() != 0:
					privacy_violations += 1
			if not c.acknowledge_handoff():
				return {"ok": false, "reason": "acknowledge failed", "controller": c}
		var visible = c.visible_hand(p)
		if visible.size() != 5:
			privacy_violations += 1
		for q in kinds.size():
			if q != p and c.visible_hand(q).size() != 0:
				privacy_violations += 1
		if c.game.is_awaiting_draw():
			var tile = c.human_draw_from_stock()
			if tile == null:
				if c.game.discards.is_empty():
					return {"ok": false, "reason": "no draw source", "controller": c}
				tile = c.human_draw_from_discard(c.game.discards[0].id)
			if tile == null:
				return {"ok": false, "reason": "human draw failed", "controller": c}
		if c.game.is_awaiting_action():
			human_turns += 1
			if c.game.can_declare_win():
				if not c.human_declare_win():
					return {"ok": false, "reason": "human win failed", "controller": c}
			else:
				var hand = c.game.hands[p]
				if not c.human_discard(hand[hand.size() - 1].id):
					return {"ok": false, "reason": "human discard failed", "controller": c}
	var finished = c.game.game_over
	var totals = 0
	for s in c.game.scores:
		totals += s
	var gained_total = 0
	for entry in c.history:
		for v in entry.gained:
			gained_total += v
	var ok = finished and privacy_violations == 0 and c.history.size() == c.game.round_number and totals == gained_total
	return {
		"ok": ok,
		"finished": finished,
		"privacy_violations": privacy_violations,
		"human_turns": human_turns,
		"guard": guard,
		"controller": c,
		"hotseat": expect_hotseat,
	}

func _test_mixed_games_finish(tc) -> void:
	var scenarios = [
		[["human", "normal"], false],
		[["human", "normal", "normal"], false],
		[["human", "human", "normal", "normal"], true],
		[["human", "human", "human", "normal", "normal"], true],
	]
	for i in scenarios.size():
		var kinds: Array = scenarios[i][0]
		var res = _play_mixed(kinds, 3000 + i)
		tc.assert_true(res.ok, "mixed game %d seats (%s) finishes cleanly: %s" % [
			kinds.size(), str(kinds), str(res.get("reason", "ok")),
		])
		if not res.ok:
			continue
		tc.assert_eq(res.hotseat, scenarios[i][1], "hotseat flag for scenario %d" % i)
		tc.assert_true(res.finished)
		tc.assert_eq(res.privacy_violations, 0)
		tc.assert_true(res.human_turns >= 1, "human took turns")
		tc.assert_eq(res.controller.history.size(), res.controller.game.round_number)
		var c = res.controller
		tc.assert_contains(_joined_log(c), "对局结束")
