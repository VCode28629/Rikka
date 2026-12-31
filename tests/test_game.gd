extends RefCounted

## Tests for the core game state machine: setup, draw/discard flow, win declaration,
## incidental completion, round rotation, end conditions and tie handling.

const Tile = preload("res://scripts/tile.gd")
const Rules = preload("res://scripts/rules.gd")
const Game = preload("res://scripts/game.gd")

func _seats(n: int, first_human: bool = false) -> Array:
	var out := []
	for i in n:
		if first_human and i == 0:
			out.append({"name": "玩家1", "type": "human"})
		else:
			out.append({"name": "AI %d" % (i + 1), "type": "ai", "ai_level": "normal"})
	return out

## Finds a deterministic seed whose start player is seat 0.
func _game_sp0(n: int):
	for seed_value in range(1, 500):
		var g = Game.new(_seats(n), seed_value)
		if g.valid and g.start_player == 0:
			return g
	return null

func _tiles(pairs: Array, base_id: int = 500) -> Array:
	var out := []
	for i in pairs.size():
		out.append(Tile.new(base_id + i, pairs[i][0], pairs[i][1]))
	return out

func _rikka_hand(base_id: int = 600) -> Array:
	return _tiles([[1, 4], [2, 4], [3, 4], [4, 4], [5, 4], [6, 4]], base_id)

func _isshiki_one_point_hand(base_id: int = 700) -> Array:
	return _tiles([[1, 3], [2, 3], [1, 3], [2, 3], [4, 3], [4, 3]], base_id)

func _hand5_all_six(base_id: int = 610) -> Array:
	return _tiles([[1, 6], [2, 6], [3, 6], [4, 6], [1, 6]], base_id)

func _hand5_runs(base_id: int = 620) -> Array:
	return _tiles([[1, 3], [2, 3], [3, 3], [2, 3], [1, 3]], base_id)

func _junk_hand_with_first(junk, base_id: int = 960) -> Array:
	var arr = [junk]
	arr.append_array(_tiles([[1, 1], [2, 2], [4, 4], [5, 5], [6, 6]], base_id))
	return arr

func run(t) -> void:
	t.suite("game setup")
	t.test("constructor rejects player counts outside 2-5 and accepts 2-5", _test_constructor_counts)
	t.test("seat configs normalize human and AI seats", _test_seat_configs)
	t.test("setup deals 5 tiles to each player and leaves 42-5P in stock", _test_setup_deal)
	t.test("same seed reproduces the same start player and deal", _test_setup_deterministic)

	t.suite("turn flow")
	t.test("drawing from stock moves a tile into hand, then a discard ends the turn", _test_draw_stock_discard)
	t.test("drawing a face-up discard takes it from the field", _test_draw_face_up)
	t.test("invalid draws and discards are rejected", _test_invalid_actions)
	t.test("draw from empty stock fails", _test_empty_stock)
	t.test("flip_tile flips only a tile in the current player's hand", _test_flip_tile)

	t.suite("win declaration and scoring")
	t.test("can_declare_win is true only for a 6-tile hand with a complete yaku", _test_can_declare)
	t.test("declare_win awards yaku plus star points and records the result", _test_declare_win_scores)
	t.test("a player may decline a win and discard instead", _test_decline_win)
	t.test("declare_win fails without six tiles or without a yaku", _test_declare_win_invalid)
	t.test("incidental completion scores each other player from face-up tiles", _test_incidental_game)
	t.test("the same face-up tile can complete multiple players' hands", _test_incidental_shared_tile)
	t.test("incidental completion takes the best tile once, not the sum", _test_incidental_max_once)

	t.suite("rounds and end conditions")
	t.test("rounds rotate the start player, reset the field and keep scores", _test_round_rotation_and_tie)
	t.test("game ends when a player reaches 10 points", _test_ten_point_end)

	t.suite("hand arrangement")
	t.test("move_hand_tile reorders the current player's hand and rejects illegal moves", _test_move_hand_tile)
	t.test("sort_hand sorts by displayed bottom then top then id", _test_sort_hand)

# --- setup ---

func _test_constructor_counts(tc) -> void:
	tc.assert_false(Game.new([], 1).valid)
	tc.assert_false(Game.new(_seats(1), 1).valid)
	tc.assert_true(Game.new(_seats(2), 1).valid)
	tc.assert_true(Game.new(_seats(3), 1).valid)
	tc.assert_true(Game.new(_seats(4), 1).valid)
	tc.assert_true(Game.new(_seats(5), 1).valid)
	tc.assert_false(Game.new(_seats(6), 1).valid)

func _test_seat_configs(tc) -> void:
	var g = Game.new([
		{"name": "玩家1", "type": "human"},
		{"name": "AI 1", "type": "ai", "ai_level": "hard"},
	], 5)
	tc.assert_true(g.valid)
	tc.assert_eq(g.players_count(), 2)
	tc.assert_true(g.is_human(0))
	tc.assert_false(g.is_human(1))
	tc.assert_eq(g.ai_level(1), "hard")
	tc.assert_eq(g.seats[0].name, "玩家1")

func _test_setup_deal(tc) -> void:
	for p in range(2, 6):
		var g = Game.new(_seats(p), 100 + p)
		tc.assert_true(g.valid, "valid for %d players" % p)
		tc.assert_eq(g.hands.size(), p)
		var seen := {}
		for i in p:
			tc.assert_eq(g.hands[i].size(), 5, "hand size player %d" % i)
			for tile in g.hands[i]:
				seen[tile.id] = true
		tc.assert_eq(g.stock.size(), 42 - 5 * p, "stock size for %d players" % p)
		for tile in g.stock:
			seen[tile.id] = true
		tc.assert_eq(seen.size(), 42, "all 42 tiles are accounted for")
		tc.assert_eq(g.discards.size(), 0)
		tc.assert_eq(g.round_number, 1)
		tc.assert_eq(g.turn_player, g.start_player)
		tc.assert_true(g.is_awaiting_draw())
		tc.assert_eq(g.scores, [0, 0, 0, 0, 0].slice(0, p))
		var expected_starts := []
		for i in p:
			expected_starts.append(1 if i == g.start_player else 0)
		tc.assert_eq(g.sp_counts, expected_starts)

func _test_setup_deterministic(tc) -> void:
	var a = Game.new(_seats(5), 4242)
	var b = Game.new(_seats(5), 4242)
	tc.assert_eq(a.start_player, b.start_player)
	var ids_a := []
	var ids_b := []
	for tile in a.stock:
		ids_a.append(tile.id)
	for tile in b.stock:
		ids_b.append(tile.id)
	tc.assert_eq(ids_a, ids_b, "stock order is reproducible")
	for i in 5:
		var hand_a := []
		var hand_b := []
		for tile in a.hands[i]:
			hand_a.append(tile.id)
		for tile in b.hands[i]:
			hand_b.append(tile.id)
		tc.assert_eq(hand_a, hand_b, "hand is reproducible")

# --- turn flow ---

func _test_draw_stock_discard(tc) -> void:
	var g = Game.new(_seats(2), 111)
	var p0 = g.turn_player
	var stock_before = g.stock.size()
	var tile = g.draw_from_stock()
	tc.assert_ne(tile, null)
	tc.assert_eq(g.hands[p0].size(), 6)
	tc.assert_eq(g.stock.size(), stock_before - 1)
	tc.assert_true(g.is_awaiting_action())
	tc.assert_eq(g.draw_from_stock(), null, "cannot draw twice")
	var discard_id = g.hands[p0][0].id
	tc.assert_true(g.discard(discard_id))
	tc.assert_eq(g.hands[p0].size(), 5)
	tc.assert_eq(g.discards.size(), 1)
	tc.assert_eq(g.discards[0].id, discard_id)
	tc.assert_eq(g.turn_player, (p0 + 1) % 2)
	tc.assert_true(g.is_awaiting_draw())

func _test_draw_face_up(tc) -> void:
	var g = Game.new(_seats(2), 222)
	var p0 = g.turn_player
	g.draw_from_stock()
	var discarded_id = g.hands[p0][0].id
	tc.assert_true(g.discard(discarded_id))
	var p1 = g.turn_player
	tc.assert_eq(p1, (p0 + 1) % 2)
	var picked = g.draw_from_discard(discarded_id)
	tc.assert_ne(picked, null)
	tc.assert_eq(picked.id, discarded_id)
	tc.assert_eq(g.discards.size(), 0)
	tc.assert_eq(g.hands[p1].size(), 6)
	tc.assert_true(g.is_awaiting_action())

func _test_invalid_actions(tc) -> void:
	var g = Game.new(_seats(2), 333)
	tc.assert_false(g.discard(g.hands[g.turn_player][0].id), "cannot discard before drawing")
	tc.assert_eq(g.draw_from_discard(9999), null, "no such face-up tile")
	tc.assert_eq(g.hands[g.turn_player].size(), 5)
	tc.assert_true(g.is_awaiting_draw())
	g.draw_from_stock()
	tc.assert_false(g.discard(9999), "cannot discard an unknown tile id")
	tc.assert_eq(g.hands[g.turn_player].size(), 6)
	tc.assert_true(g.is_awaiting_action())
	tc.assert_eq(g.draw_from_stock(), null, "cannot draw while holding 6 tiles")

func _test_empty_stock(tc) -> void:
	var g = Game.new(_seats(2), 444)
	g.stock.clear()
	tc.assert_eq(g.draw_from_stock(), null)
	tc.assert_true(g.is_awaiting_draw())
	tc.assert_eq(g.hands[g.turn_player].size(), 5)

func _test_flip_tile(tc) -> void:
	var g = Game.new(_seats(2), 555)
	var p = g.turn_player
	var tile = g.hands[p][0]
	var old_top = tile.top
	var old_bottom = tile.bottom
	tc.assert_true(g.flip_tile(tile.id))
	tc.assert_eq(g.hands[p][0].top, old_bottom)
	tc.assert_eq(g.hands[p][0].bottom, old_top)
	var other = g.hands[(p + 1) % 2][0]
	tc.assert_false(g.flip_tile(other.id), "cannot flip another player's tile")
	tc.assert_true(g.flip_tile(tile.id))
	tc.assert_eq(g.hands[p][0].top, old_top)

# --- win declaration and scoring ---

func _test_can_declare(tc) -> void:
	var g = Game.new(_seats(2), 666)
	var p = g.turn_player
	tc.assert_false(g.can_declare_win(), "5 tiles cannot win")
	g.draw_from_stock()
	g.hands[p] = _rikka_hand()
	tc.assert_true(g.can_declare_win())
	var ev = g.evaluate_current()
	tc.assert_eq(ev.yaku, Rules.YAKU_RIKKA)
	tc.assert_eq(ev.total_points, 7)
	g.hands[p] = _tiles([[1, 1], [3, 3], [5, 5], [2, 4], [2, 6], [4, 6]], 800)
	tc.assert_false(g.can_declare_win())
	tc.assert_eq(g.evaluate_current().yaku, Rules.YAKU_NONE)

func _test_declare_win_scores(tc) -> void:
	var g = _game_sp0(2)
	tc.assert_ne(g, null)
	g.draw_from_stock()
	g.hands[0] = _rikka_hand(600)
	tc.assert_true(g.declare_win())
	tc.assert_eq(g.scores, [7, 0])
	tc.assert_true(g.is_round_over())
	tc.assert_false(g.is_awaiting_draw())
	tc.assert_false(g.game_over)
	tc.assert_eq(g.round_result.winner, 0)
	tc.assert_eq(g.round_result.winner_result.yaku, Rules.YAKU_RIKKA)
	tc.assert_eq(g.round_result.winner_result.base_points, 6)
	tc.assert_eq(g.round_result.winner_result.star_count, 1)
	tc.assert_eq(g.round_result.winner_result.total_points, 7)
	tc.assert_eq(g.round_result.gained, [7, 0])
	tc.assert_eq(g.round_result.scores, [7, 0])
	tc.assert_eq(g.round_result.winner_tiles.size(), 6)

func _test_decline_win(tc) -> void:
	var g = Game.new(_seats(2), 777)
	var p = g.turn_player
	g.draw_from_stock()
	g.hands[p] = _rikka_hand()
	tc.assert_true(g.can_declare_win())
	var discard_id = g.hands[p][0].id
	tc.assert_true(g.discard(discard_id))
	tc.assert_true(g.is_awaiting_draw())
	tc.assert_eq(g.turn_player, (p + 1) % 2)
	tc.assert_eq(g.scores, [0, 0])
	tc.assert_eq(g.round_result, {})
	tc.assert_eq(g.discards.size(), 1)

func _test_declare_win_invalid(tc) -> void:
	var g = Game.new(_seats(2), 888)
	var p = g.turn_player
	tc.assert_false(g.declare_win(), "cannot declare before drawing")
	g.draw_from_stock()
	tc.assert_false(g.declare_win(), "random hand without yaku cannot declare")
	tc.assert_true(g.is_awaiting_action())
	g.hands[p] = _tiles([[1, 1], [3, 3], [5, 5], [2, 4], [2, 6], [4, 6]], 800)
	tc.assert_false(g.declare_win())
	tc.assert_eq(g.scores, [0, 0])

func _test_incidental_game(tc) -> void:
	var g = _game_sp0(3)
	tc.assert_ne(g, null)
	# Turn 0 (p0): discard a harmless known junk tile (5,5).
	g.draw_from_stock()
	g.hands[0] = _junk_hand_with_first(Tile.new(950, 5, 5), 960)
	tc.assert_true(g.discard(950))
	# Turn 1 (p1): set up a hand that needs the (6,6) star tile to complete isshiki.
	g.draw_from_stock()
	var hand5_a = _hand5_all_six(610)
	hand5_a.append(Tile.new(901, 6, 6))
	g.hands[1] = hand5_a
	tc.assert_true(g.discard(901))
	# Turn 2 (p2): set up a hand that completes sanren with the star tile (3,3).
	g.draw_from_stock()
	var hand5_b = _hand5_runs(620)
	hand5_b.append(Tile.new(902, 3, 3))
	g.hands[2] = hand5_b
	tc.assert_true(g.discard(902))
	# Turn 0 (p0): declare rikka.
	tc.assert_eq(g.turn_player, 0)
	g.draw_from_stock()
	g.hands[0] = _rikka_hand(630)
	tc.assert_true(g.declare_win())
	tc.assert_true(g.is_round_over())
	tc.assert_eq(g.scores, [7, 2, 5])
	tc.assert_eq(g.round_result.winner, 0)
	var inc = g.round_result.incidental
	tc.assert_eq(inc.size(), 2)
	tc.assert_eq(inc[0].player, 1)
	tc.assert_eq(inc[0].result.yaku, Rules.YAKU_ISSHIKI)
	tc.assert_eq(inc[0].result.total_points, 2)
	tc.assert_eq(inc[0].result.used_tile_id, 901)
	tc.assert_eq(inc[1].player, 2)
	tc.assert_eq(inc[1].result.yaku, Rules.YAKU_SANREN)
	tc.assert_eq(inc[1].result.total_points, 5)
	tc.assert_eq(inc[1].result.used_tile_id, 902)
	tc.assert_eq(g.round_result.gained, [7, 2, 5])
	tc.assert_eq(g.discards.size(), 3, "borrowed tiles stay on the field")
	tc.assert_eq(g.hands[1].size(), 5)
	tc.assert_eq(g.hands[2].size(), 5)
	tc.assert_false(g.game_over)

func _test_incidental_shared_tile(tc) -> void:
	var g = _game_sp0(3)
	tc.assert_ne(g, null)
	# Turn 0: p0 discards the star tile (6,6) that both others will borrow.
	g.draw_from_stock()
	g.hands[0] = _junk_hand_with_first(Tile.new(901, 6, 6), 960)
	tc.assert_true(g.discard(901))
	# Turn 1: p1 discards a junk tile and keeps the shared 5-tile hand.
	g.draw_from_stock()
	var h1 = _hand5_all_six(610)
	h1.append(Tile.new(950, 5, 5))
	g.hands[1] = h1
	tc.assert_true(g.discard(950))
	# Turn 2: p2 does the same with an independent copy of the tile ids.
	g.draw_from_stock()
	var h2 = _hand5_all_six(640)
	h2.append(Tile.new(951, 4, 4))
	g.hands[2] = h2
	tc.assert_true(g.discard(951))
	# Turn 0: p0 wins.
	g.draw_from_stock()
	g.hands[0] = _rikka_hand(660)
	tc.assert_true(g.declare_win())
	tc.assert_eq(g.scores, [7, 2, 2])
	tc.assert_eq(g.round_result.incidental.size(), 2)
	tc.assert_eq(g.round_result.incidental[0].result.used_tile_id, 901)
	tc.assert_eq(g.round_result.incidental[1].result.used_tile_id, 901)
	tc.assert_eq(g.round_result.incidental[0].result.total_points, 2)
	tc.assert_eq(g.round_result.incidental[1].result.total_points, 2)
	tc.assert_eq(g.discards.size(), 3)

func _test_incidental_max_once(tc) -> void:
	var g = _game_sp0(2)
	tc.assert_ne(g, null)
	# Turn 0: p0 discards low tile (3,5).
	g.draw_from_stock()
	var low_hand = [Tile.new(901, 3, 5)]
	low_hand.append_array(_tiles([[1, 1], [2, 2], [4, 4], [6, 6], [5, 5]], 960))
	g.hands[0] = low_hand
	tc.assert_true(g.discard(901))
	# Turn 1: p1 holds a hand that completes with (3,5) for 2 points and with (3,3)
	# for 5 points; p1 discards the (3,3) high tile.
	g.draw_from_stock()
	var h = _hand5_runs(620)
	h.append(Tile.new(902, 3, 3))
	g.hands[1] = h
	tc.assert_true(g.discard(902))
	# Turn 0: p0 wins rikka.
	g.draw_from_stock()
	g.hands[0] = _rikka_hand(630)
	tc.assert_true(g.declare_win())
	tc.assert_eq(g.scores, [7, 5])
	tc.assert_eq(g.round_result.incidental.size(), 1)
	tc.assert_eq(g.round_result.incidental[0].result.total_points, 5)
	tc.assert_eq(g.round_result.incidental[0].result.used_tile_id, 902)

# --- rounds and end conditions ---

func _test_round_rotation_and_tie(tc) -> void:
	var g = _game_sp0(2)
	tc.assert_ne(g, null)
	# Round 1: SP 0 wins rikka (7 points).
	g.draw_from_stock()
	g.hands[0] = _rikka_hand(600)
	tc.assert_true(g.declare_win())
	tc.assert_eq(g.scores, [7, 0])
	tc.assert_eq(g.round_number, 1)
	tc.assert_eq(g.sp_counts, [1, 0])
	tc.assert_false(g.game_over)
	tc.assert_true(g.next_round())
	tc.assert_eq(g.round_number, 2)
	tc.assert_eq(g.start_player, 1)
	tc.assert_eq(g.turn_player, 1)
	tc.assert_eq(g.sp_counts, [1, 1])
	tc.assert_eq(g.scores, [7, 0])
	for i in 2:
		tc.assert_eq(g.hands[i].size(), 5)
	tc.assert_eq(g.stock.size(), 32)
	tc.assert_eq(g.discards.size(), 0)
	tc.assert_true(g.is_awaiting_draw())
	# Round 2 (SP 1): p1 wins a 1-point isshiki.
	g.draw_from_stock()
	g.hands[1] = _isshiki_one_point_hand(700)
	tc.assert_true(g.declare_win())
	tc.assert_eq(g.scores, [7, 1])
	tc.assert_false(g.game_over)
	# Round 3 (SP 0): p0 wins a 1-point isshiki.
	tc.assert_true(g.next_round())
	tc.assert_eq(g.round_number, 3)
	tc.assert_eq(g.start_player, 0)
	tc.assert_eq(g.sp_counts, [2, 1])
	g.draw_from_stock()
	g.hands[0] = _isshiki_one_point_hand(710)
	tc.assert_true(g.declare_win())
	tc.assert_eq(g.scores, [8, 1])
	tc.assert_false(g.game_over)
	# Round 4 (SP 1): p1 wins rikka → 8:8 tie, everyone was SP twice.
	tc.assert_true(g.next_round())
	tc.assert_eq(g.round_number, 4)
	tc.assert_eq(g.start_player, 1)
	tc.assert_eq(g.sp_counts, [2, 2])
	g.draw_from_stock()
	g.hands[1] = _rikka_hand(720)
	tc.assert_true(g.declare_win())
	tc.assert_true(g.game_over)
	tc.assert_eq(g.scores, [8, 8])
	tc.assert_eq(g.champions, [0, 1])
	tc.assert_eq(g.round_result.champions, [0, 1])
	tc.assert_true(g.round_result.game_over)
	tc.assert_false(g.next_round(), "no next round after game over")
	tc.assert_eq(g.round_number, 4)
	tc.assert_true(g.is_round_over())

func _test_ten_point_end(tc) -> void:
	var g = _game_sp0(2)
	tc.assert_ne(g, null)
	# Round 1: p0 wins rikka (7).
	g.draw_from_stock()
	g.hands[0] = _rikka_hand(600)
	tc.assert_true(g.declare_win())
	tc.assert_false(g.game_over)
	tc.assert_true(g.next_round())
	tc.assert_eq(g.turn_player, 1)
	# Round 2: p1 draws and discards, then p0 wins another rikka → 14 points.
	g.draw_from_stock()
	tc.assert_true(g.discard(g.hands[1][0].id))
	g.draw_from_stock()
	g.hands[0] = _rikka_hand(610)
	tc.assert_true(g.declare_win())
	tc.assert_eq(g.scores[0], 14)
	tc.assert_true(g.game_over)
	tc.assert_eq(g.champions, [0])
	tc.assert_true(g.round_result.game_over)
	tc.assert_false(g.next_round())

# --- hand arrangement ---

func _test_move_hand_tile(tc) -> void:
	var g = Game.new(_seats(2), 1234)
	var p = g.turn_player
	var ids := []
	for tile in g.hands[p]:
		ids.append(tile.id)
	tc.assert_eq(g.move_hand_tile(p, ids[4], 0), true, "last tile moves to the front")
	var after := []
	for tile in g.hands[p]:
		after.append(tile.id)
	tc.assert_eq(after, [ids[4], ids[0], ids[1], ids[2], ids[3]])
	tc.assert_eq(g.hands[p].size(), 5)
	tc.assert_eq(g.move_hand_tile(p, ids[4], 0), false, "already at index 0")
	tc.assert_eq(g.move_hand_tile(p, 9999, 0), false, "unknown tile id")
	var other = (p + 1) % 2
	var other_id = g.hands[other][0].id
	tc.assert_eq(g.move_hand_tile(other, other_id, 0), false, "not that player's turn")
	tc.assert_true(g.is_awaiting_draw(), "arranging does not change the phase")
	# The drawn 6th tile can also be moved to the front.
	g.draw_from_stock()
	var six: Array = g.hands[p]
	var drawn_id = six[six.size() - 1].id
	tc.assert_eq(g.move_hand_tile(p, drawn_id, 0), true)
	tc.assert_eq(g.hands[p][0].id, drawn_id)
	tc.assert_eq(g.hands[p].size(), 6)
	tc.assert_true(g.is_awaiting_action())
	# The turn still completes normally with the reordered hand.
	tc.assert_true(g.discard(g.hands[p][0].id))

func _test_sort_hand(tc) -> void:
	var g = Game.new(_seats(2), 2345)
	var p = g.turn_player
	g.hands[p] = [
		Tile.new(901, 2, 5), Tile.new(902, 1, 3), Tile.new(903, 5, 5),
		Tile.new(904, 1, 1), Tile.new(905, 3, 4),
	]
	tc.assert_true(g.sort_hand(p))
	var got := []
	for tile in g.hands[p]:
		got.append(tile.id)
	# (1,1) bottom 1; (1,3) bottom 3; (3,4) bottom 4; (2,5) bottom 5 top 2; (5,5) bottom 5 top 5
	tc.assert_eq(got, [904, 902, 905, 901, 903])
	tc.assert_eq(g.hands[p].size(), 5)
	var other = (p + 1) % 2
	tc.assert_false(g.sort_hand(other), "cannot sort another player's hand")
	g.draw_from_stock()
	tc.assert_true(g.sort_hand(p))
	tc.assert_eq(g.hands[p].size(), 6)
	# ascending by bottom, then top, then id
	for i in range(1, g.hands[p].size()):
		var a = g.hands[p][i - 1]
		var b = g.hands[p][i]
		var ordered: bool = (a.bottom < b.bottom) or (a.bottom == b.bottom and (a.top < b.top or (a.top == b.top and a.id < b.id)))
		tc.assert_true(ordered, "sorted at index %d" % i)
