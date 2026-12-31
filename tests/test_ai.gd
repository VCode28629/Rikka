extends RefCounted

## Tests for AI difficulty levels: legality, completion, reproducibility, distinct
## strategies and strength (hard outscores easy on fixed-seed matches).

const Tile = preload("res://scripts/tile.gd")
const Rules = preload("res://scripts/rules.gd")
const Game = preload("res://scripts/game.gd")
const Controller = preload("res://scripts/game_controller.gd")
const AIPlayer = preload("res://scripts/ai.gd")

const LEVELS := ["easy", "normal", "hard"]

func _configs(kinds: Array) -> Array:
	var out := []
	for i in kinds.size():
		var k: String = kinds[i]
		if k == "human":
			out.append({"name": "玩家%d" % (i + 1), "type": "human"})
		else:
			out.append({"name": "AI %d" % (i + 1), "type": "ai", "ai_level": k})
	return out

func _tiles(pairs: Array, base_id: int = 500) -> Array:
	var out := []
	for i in pairs.size():
		out.append(Tile.new(base_id + i, pairs[i][0], pairs[i][1]))
	return out

const HARMLESS_FIVE := [[1, 1], [3, 3], [5, 5], [2, 4], [2, 6]]

func _crafted_game(hand_pairs: Array, opp_pairs: Array, field_pairs: Array = [], base_id: int = 500) -> Game:
	var kinds = ["hard", "hard"]
	var game = Game.new(_configs(kinds), 1)
	game.turn_player = 0
	game.hands[0] = _tiles(hand_pairs, base_id)
	game.hands[1] = _tiles(opp_pairs, base_id + 100)
	game.discards = _tiles(field_pairs, base_id + 200)
	game.phase = Game.Phase.DECIDE
	return game

func _find_id(tiles: Array, top: int, bottom: int) -> int:
	for tile in tiles:
		if (tile.top == top and tile.bottom == bottom) or (tile.top == bottom and tile.bottom == top):
			return tile.id
	return -1

func _hand_contains_id(tiles: Array, id: int) -> bool:
	for tile in tiles:
		if tile.id == id:
			return true
	return false

func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng

func run(t) -> void:
	t.suite("AI legality and completion")
	t.test("all three levels produce only legal decisions and finish 2-player and 5-player games", _test_ai_legality_and_completion)
	t.test("controller simulations with each level are reproducible", _test_controller_level_reproducible)

	t.suite("distance evaluation and normal level")
	t.test("distances: five tiles sharing a bottom are tenpai for isshiki and rikka", _test_distances_isshiki)
	t.test("distances: five distinct tops under one bottom are tenpai for rikka", _test_distances_rikka)
	t.test("distances: two runs sharing a bottom give tenpai for sanren", _test_distances_sanren)
	t.test("distances: a scattered hand is several tiles away for every yaku", _test_distances_far)
	t.test("normal discards the only tile that keeps a tenpai hand", _test_normal_keeps_tenpai)

	t.suite("hard level extras")
	t.test("hard keeps star tiles when progress is tied", _test_hard_keeps_stars)
	t.test("hard hand value rewards incidental completion from face-up field tiles", _test_hard_values_incidental)
	t.test("hard avoids feeding an opponent's incidental 六華 while normal keeps tenpai", _test_hard_defense)
	t.test("hard takes a face-up tile that completes a yaku immediately", _test_hard_takes_winning_face_up)
	t.test("easy sometimes leaves tenpai while normal always keeps it", _test_easy_not_always_optimal)
	t.test("hard outscores easy across fixed-seed mixed matches", _test_hard_outscores_easy)

# --- legality and completion ---

func _validate_level_games(level: String, player_counts: Array, tc) -> void:
	for count in player_counts:
		var kinds = []
		for i in count:
			kinds.append(level)
		var seed_value = 9000 + count * 17 + LEVELS.find(level) * 101
		var game = Game.new(_configs(kinds), seed_value)
		var rng = _rng(seed_value * 7919 + 3)
		var guard = 0
		while not game.game_over and guard < 40000:
			guard += 1
			if game.is_round_over():
				tc.assert_true(game.next_round(), "%s: next_round works" % level)
				continue
			var p = game.turn_player
			if game.is_awaiting_draw():
				var d = AIPlayer.choose_draw(game, p, level, rng)
				tc.assert_true(d is Dictionary, "%s: draw decision is a dictionary" % level)
				var source = str(d.get("source", ""))
				if source == "stock":
					tc.assert_false(game.stock.is_empty(), "%s: stock draw only when stock has tiles" % level)
					tc.assert_ne(game.draw_from_stock(), null, "%s: stock draw succeeds" % level)
				else:
					tc.assert_eq(source, "discard", "%s: draw source valid" % level)
					var tile_id = int(d.get("tile_id", -1))
					var legal = false
					for tile in game.discards:
						if tile.id == tile_id:
							legal = true
					tc.assert_true(legal, "%s: face-up tile id exists in field" % level)
					if legal:
						tc.assert_ne(game.draw_from_discard(tile_id), null, "%s: face-up draw succeeds" % level)
			if game.is_awaiting_action():
				tc.assert_eq(game.hands[p].size(), 6, "%s: AI holds 6 tiles before acting" % level)
				var a = AIPlayer.choose_action(game, p, level, rng)
				tc.assert_true(a is Dictionary, "%s: action decision is a dictionary" % level)
				var action = str(a.get("action", ""))
				if action == "win":
					tc.assert_true(game.can_declare_win(), "%s: win declared only with a yaku" % level)
					if game.can_declare_win():
						tc.assert_true(game.declare_win(), "%s: win declaration succeeds" % level)
				else:
					tc.assert_eq(action, "discard", "%s: action is win or discard" % level)
					var tile_id2 = int(a.get("tile_id", -1))
					var legal2 = _hand_contains_id(game.hands[p], tile_id2)
					tc.assert_true(legal2, "%s: discarded tile is in hand" % level)
					if legal2:
						tc.assert_true(game.discard(tile_id2), "%s: discard succeeds" % level)
		tc.assert_true(game.game_over, "%s AI finishes a %d-player game" % [level, count])
		tc.assert_true(game.round_number >= 2, "%s: multiple rounds played" % level)
		tc.assert_true(game.champions.size() >= 1, "%s: champions determined" % level)

func _test_ai_legality_and_completion(tc) -> void:
	for level in LEVELS:
		_validate_level_games(level, [2, 5], tc)

func _test_controller_level_reproducible(tc) -> void:
	for i in LEVELS.size():
		var level: String = LEVELS[i]
		var kinds = [level, level, level]
		var seed_value = 555 + i
		var a = Controller.new(_configs(kinds), seed_value)
		var b = Controller.new(_configs(kinds), seed_value)
		tc.assert_true(a.simulate_game(40000), "%s simulation finishes (a)" % level)
		tc.assert_true(b.simulate_game(40000), "%s simulation finishes (b)" % level)
		tc.assert_eq(a.game.scores, b.game.scores, "%s: same scores for same seed" % level)
		tc.assert_eq(a.game.round_number, b.game.round_number, "%s: same rounds for same seed" % level)
		tc.assert_eq(a.log, b.log, "%s: same log for same seed" % level)
		tc.assert_eq(a.history.size(), b.history.size(), "%s: same history size" % level)

# --- distance evaluation ---

func _test_distances_isshiki(tc) -> void:
	var d = AIPlayer.distances(_tiles([[1, 3], [2, 3], [4, 3], [1, 3], [3, 3]], 500))
	tc.assert_eq(d.isshiki, 0, "isshiki tenpai")
	tc.assert_eq(d.rikka, 1, "one duplicate top leaves rikka one tile away")

func _test_distances_rikka(tc) -> void:
	var d = AIPlayer.distances(_tiles([[1, 4], [2, 4], [3, 4], [4, 4], [5, 4]], 500))
	tc.assert_eq(d.isshiki, 0)
	tc.assert_eq(d.rikka, 0)
	tc.assert_eq(d.sanren, 0)

func _test_distances_sanren(tc) -> void:
	var d = AIPlayer.distances(_tiles([[1, 2], [2, 2], [2, 3], [2, 4], [2, 5]], 500))
	tc.assert_eq(d.sanren, 0, "sanren tenpai")
	tc.assert_eq(d.isshiki, 0)

func _test_distances_far(tc) -> void:
	var d = AIPlayer.distances(_tiles(HARMLESS_FIVE, 500))
	tc.assert_eq(d.isshiki, 3)
	tc.assert_eq(d.rikka, 3)
	tc.assert_between(d.sanren, 2, 5)

func _test_normal_keeps_tenpai(tc) -> void:
	var hand = [[1, 4], [2, 4], [3, 4], [4, 4], [5, 4], [2, 6]]
	var game = _crafted_game(hand, HARMLESS_FIVE, [])
	var junk_id = _find_id(game.hands[0], 2, 6)
	tc.assert_true(junk_id >= 0)
	for seed_value in range(1, 11):
		var a = AIPlayer.choose_action(game, 0, "normal", _rng(seed_value))
		tc.assert_eq(str(a.get("action", "")), "discard")
		tc.assert_eq(int(a.get("tile_id", -1)), junk_id, "normal keeps the four-bottom tenpai")

# --- hard extras ---

func _test_hard_keeps_stars(tc) -> void:
	# Non-winning 6-tile hand: discarding the star (3,3) and discarding a non-star
	# both leave a sanren tenpai, so the ★ bonus is the deciding factor.
	var hand = [[2, 4], [2, 3], [2, 5], [1, 5], [1, 3], [3, 3]]
	var game = _crafted_game(hand, HARMLESS_FIVE, [])
	var star_id = _find_id(game.hands[0], 3, 3)
	tc.assert_true(star_id >= 0)
	var a = AIPlayer.choose_action(game, 0, "hard", _rng(1))
	tc.assert_eq(str(a.get("action", "")), "discard")
	var picked = int(a.get("tile_id", -1))
	tc.assert_true(_hand_contains_id(game.hands[0], picked), "hard discards a tile from hand")
	tc.assert_ne(picked, star_id, "hard keeps the star tile when progress is tied")

func _test_hard_values_incidental(tc) -> void:
	var hand5 = [[1, 6], [2, 6], [3, 6], [4, 6], [1, 6]]
	var game = _crafted_game([[2, 4], [3, 5], [1, 1], [5, 5], [4, 4], [2, 2]], HARMLESS_FIVE, [[6, 6]])
	var tiles5 = _tiles(hand5, 800)
	var with_field = AIPlayer.hard_hand_value(tiles5, game, 0)
	game.discards = []
	var without_field = AIPlayer.hard_hand_value(tiles5, game, 0)
	tc.assert_true(with_field > without_field + 0.5, "field (6,6) adds incidental value (%.2f vs %.2f)" % [with_field, without_field])

func _test_hard_defense(tc) -> void:
	var hand6 = [[1, 3], [2, 3], [3, 3], [2, 3], [1, 3], [6, 6]]
	var opp5 = [[1, 6], [2, 6], [3, 6], [4, 6], [5, 6]]
	var game = _crafted_game(hand6, opp5, [])
	var danger_id = _find_id(game.hands[0], 6, 6)
	tc.assert_true(danger_id >= 0)
	var normal_choice = AIPlayer.choose_action(game, 0, "normal", _rng(1))
	tc.assert_eq(str(normal_choice.get("action", "")), "discard")
	tc.assert_eq(int(normal_choice.get("tile_id", -1)), danger_id, "normal keeps tenpai and ignores incidental risk")
	var hard_choice = AIPlayer.choose_action(game, 0, "hard", _rng(1))
	tc.assert_eq(str(hard_choice.get("action", "")), "discard")
	var picked = int(hard_choice.get("tile_id", -1))
	tc.assert_true(_hand_contains_id(game.hands[0], picked), "hard discard is legal")
	tc.assert_ne(picked, danger_id, "hard avoids discarding the tile that completes the opponent's 六華")

func _test_hard_takes_winning_face_up(tc) -> void:
	var hand5 = [[1, 6], [2, 6], [3, 6], [4, 6], [1, 6]]
	var kinds = ["hard", "hard"]
	var game = Game.new(_configs(kinds), 1)
	game.turn_player = 0
	game.hands[0] = _tiles(hand5, 800)
	game.hands[1] = _tiles(HARMLESS_FIVE, 850)
	game.discards = _tiles([[6, 6]], 900)
	game.phase = Game.Phase.TURN_START
	var win_tile_id = game.discards[0].id
	var hard_draw = AIPlayer.choose_draw(game, 0, "hard", _rng(3))
	tc.assert_eq(str(hard_draw.get("source", "")), "discard")
	tc.assert_eq(int(hard_draw.get("tile_id", -1)), win_tile_id)
	var normal_draw = AIPlayer.choose_draw(game, 0, "normal", _rng(3))
	tc.assert_eq(str(normal_draw.get("source", "")), "discard")
	tc.assert_eq(int(normal_draw.get("tile_id", -1)), win_tile_id)

func _test_easy_not_always_optimal(tc) -> void:
	var hand = [[1, 4], [2, 4], [3, 4], [4, 4], [5, 4], [2, 6]]
	var game = _crafted_game(hand, HARMLESS_FIVE, [])
	var junk_id = _find_id(game.hands[0], 2, 6)
	var easy_non_junk = 0
	for seed_value in range(1, 41):
		var a = AIPlayer.choose_action(game, 0, "easy", _rng(seed_value))
		tc.assert_eq(str(a.get("action", "")), "discard")
		var picked = int(a.get("tile_id", -1))
		tc.assert_true(_hand_contains_id(game.hands[0], picked), "easy discard is legal")
		if picked != junk_id:
			easy_non_junk += 1
	tc.assert_true(easy_non_junk >= 1, "easy sometimes misses the tenpai-keeping discard")
	for seed_value in range(1, 11):
		var a = AIPlayer.choose_action(game, 0, "normal", _rng(seed_value))
		tc.assert_eq(int(a.get("tile_id", -1)), junk_id, "normal always keeps tenpai")

func _test_hard_outscores_easy(tc) -> void:
	var kinds = ["hard", "normal", "easy"]
	var seeds = [4201, 4202, 4203, 4204, 4205, 4206, 4207, 4208, 4209, 4210]
	var totals = {"hard": 0, "normal": 0, "easy": 0}
	var games_won = {"hard": 0, "normal": 0, "easy": 0}
	for seed_value in seeds:
		var c = Controller.new(_configs(kinds), seed_value)
		tc.assert_true(c.simulate_game(40000), "mixed game finishes for seed %d" % seed_value)
		for ch in c.game.champions:
			var lvl = kinds[ch]
			games_won[lvl] += 1
		for seat in kinds.size():
			totals[kinds[seat]] += c.game.scores[seat]
	tc.assert_true(totals.hard > totals.easy, "hard total (%d) beats easy total (%d) across %d fixed-seed matches" % [
		totals.hard, totals.easy, seeds.size(),
	])
	tc.assert_between(totals.hard, 1, 100000)
