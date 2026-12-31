extends RefCounted

## Tests for the pure rule engine: tiles, deck, hand evaluation, incidental completion.

const Tile = preload("res://scripts/tile.gd")
const Rules = preload("res://scripts/rules.gd")

func _t(a: int, b: int, id: int = -1):
	return Tile.new(id, a, b)

func _hand(pairs: Array) -> Array:
	var out := []
	for i in pairs.size():
		out.append(Tile.new(i, pairs[i][0], pairs[i][1]))
	return out

func run(t) -> void:
	t.suite("tile")
	t.test("star tile is one whose top equals bottom", _test_tile_star)
	t.test("flipped returns a new tile with sides swapped and same id", _test_tile_flipped)

	t.suite("deck")
	t.test("create_deck returns 42 tiles: 21 unordered pairs twice, 12 stars", _test_deck_composition)

	t.suite("hand evaluation")
	t.test("isshiki: all bottoms same, scores 1, no star bonus when no double", _test_isshiki_plain)
	t.test("isshiki: each double tile in hand adds 1 star point", _test_isshiki_star)
	t.test("isshiki: evaluation does not depend on stored orientation", _test_isshiki_orientation)
	t.test("sanren: two runs of 3 with different bottoms, base 3 plus stars", _test_sanren_basic)
	t.test("sanren: rejects 6-1-2 wrapping sequence", _test_sanren_reject_612)
	t.test("sanren: rejects 5-6-1 wrapping sequence", _test_sanren_reject_561)
	t.test("sanren: both runs may share the same bottom and outranks isshiki", _test_sanren_same_bottom)
	t.test("rikka: bottoms all same and tops are 1..6, base 6 plus one star = 7", _test_rikka_basic)
	t.test("rikka: outranks isshiki and sanren when all are satisfied", _test_rikka_highest)
	t.test("no yaku returns zero even when star tiles are present", _test_no_yaku)
	t.test("evaluate_hand requires exactly 6 tiles", _test_wrong_size)

	t.suite("incidental completion (tsuide ni kansei)")
	t.test("returns none and used_tile_id -1 when no face-up tile completes a yaku", _test_incidental_none)
	t.test("completes isshiki with a borrowed tile and counts the borrowed tile's star", _test_incidental_star)
	t.test("picks the highest scoring among several completing face-up tiles", _test_incidental_best)
	t.test("does not mutate the hand or the face-up list", _test_incidental_no_mutation)
	t.test("requires a 5-tile hand, otherwise returns none", _test_incidental_wrong_size)

	t.suite("game end rules")
	t.test("game is over when a score reaches 10", _test_end_score_10)
	t.test("game is over when every player was start player twice", _test_end_sp_twice)
	t.test("champions returns all tied top scorers", _test_champions_tie)

# --- tile ---

func _test_tile_star(tc) -> void:
	tc.assert_true(_t(3, 3).is_star())
	tc.assert_false(_t(3, 4).is_star())

func _test_tile_flipped(tc) -> void:
	var tile = Tile.new(7, 2, 5)
	var flipped = tile.flipped()
	tc.assert_eq(flipped.id, 7)
	tc.assert_eq(flipped.top, 5)
	tc.assert_eq(flipped.bottom, 2)
	tc.assert_eq(tile.top, 2)
	tc.assert_eq(tile.bottom, 5)

# --- deck ---

func _test_deck_composition(tc) -> void:
	var deck = Rules.create_deck()
	tc.assert_eq(deck.size(), 42)
	var ids := {}
	var kind_counts := {}
	var star_count := 0
	for tile in deck:
		tc.assert_between(tile.top, 1, 6, "top range")
		tc.assert_between(tile.bottom, 1, 6, "bottom range")
		tc.assert_true(tile.top <= tile.bottom, "canonical unordered pair")
		ids[tile.id] = true
		var key = "%d-%d" % [tile.top, tile.bottom]
		kind_counts[key] = kind_counts.get(key, 0) + 1
		if tile.is_star():
			star_count += 1
	tc.assert_eq(ids.size(), 42, "unique ids")
	tc.assert_eq(kind_counts.size(), 21, "21 tile kinds")
	for key in kind_counts:
		tc.assert_eq(kind_counts[key], 2, "two copies of " + key)
	tc.assert_eq(star_count, 12, "6 double pairs x 2 copies are stars")

# --- hand evaluation ---

func _test_isshiki_plain(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 3], [2, 3], [4, 3], [5, 3], [1, 3], [2, 3]]))
	tc.assert_eq(res.yaku, Rules.YAKU_ISSHIKI)
	tc.assert_eq(res.base_points, 1)
	tc.assert_eq(res.star_count, 0)
	tc.assert_eq(res.total_points, 1)
	tc.assert_contains(res.display_name, "一色")

func _test_isshiki_star(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 3], [2, 3], [4, 3], [5, 3], [3, 3], [2, 3]]))
	tc.assert_eq(res.yaku, Rules.YAKU_ISSHIKI)
	tc.assert_eq(res.base_points, 1)
	tc.assert_eq(res.star_count, 1)
	tc.assert_eq(res.total_points, 2)

func _test_isshiki_orientation(tc) -> void:
	var tiles = [
		Tile.new(0, 3, 1), Tile.new(1, 2, 3), Tile.new(2, 4, 3),
		Tile.new(3, 5, 3), Tile.new(4, 1, 3), Tile.new(5, 2, 3),
	]
	var res = Rules.evaluate_hand(tiles)
	tc.assert_eq(res.yaku, Rules.YAKU_ISSHIKI)
	tc.assert_eq(res.total_points, 1)

func _test_sanren_basic(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 1], [1, 2], [1, 3], [2, 4], [2, 5], [2, 6]]))
	tc.assert_eq(res.yaku, Rules.YAKU_SANREN)
	tc.assert_eq(res.base_points, 3)
	tc.assert_eq(res.star_count, 1)
	tc.assert_eq(res.total_points, 4)
	tc.assert_contains(res.display_name, "三連")

func _test_sanren_reject_612(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 2], [2, 5], [2, 6], [1, 2], [2, 5], [2, 6]]))
	tc.assert_eq(res.yaku, Rules.YAKU_ISSHIKI)
	tc.assert_eq(res.total_points, 1)

func _test_sanren_reject_561(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 1], [1, 2], [1, 6], [1, 1], [1, 2], [1, 6]]))
	tc.assert_eq(res.yaku, Rules.YAKU_ISSHIKI)
	tc.assert_eq(res.base_points, 1)
	tc.assert_eq(res.star_count, 2)
	tc.assert_eq(res.total_points, 3)

func _test_sanren_same_bottom(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 5], [2, 5], [3, 5], [2, 5], [3, 5], [4, 5]]))
	tc.assert_eq(res.yaku, Rules.YAKU_SANREN)
	tc.assert_eq(res.base_points, 3)
	tc.assert_eq(res.star_count, 0)
	tc.assert_eq(res.total_points, 3)

func _test_rikka_basic(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 2], [2, 2], [2, 3], [2, 4], [2, 5], [2, 6]]))
	tc.assert_eq(res.yaku, Rules.YAKU_RIKKA)
	tc.assert_eq(res.base_points, 6)
	tc.assert_eq(res.star_count, 1)
	tc.assert_eq(res.total_points, 7)
	tc.assert_contains(res.display_name, "六華")

func _test_rikka_highest(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 4], [2, 4], [3, 4], [4, 4], [4, 5], [4, 6]]))
	tc.assert_eq(res.yaku, Rules.YAKU_RIKKA)
	tc.assert_eq(res.total_points, 7)

func _test_no_yaku(tc) -> void:
	var res = Rules.evaluate_hand(_hand([[1, 1], [3, 3], [5, 5], [2, 4], [2, 6], [4, 6]]))
	tc.assert_eq(res.yaku, Rules.YAKU_NONE)
	tc.assert_eq(res.base_points, 0)
	tc.assert_eq(res.star_count, 3)
	tc.assert_eq(res.total_points, 0)

func _test_wrong_size(tc) -> void:
	tc.assert_eq(Rules.evaluate_hand(_hand([[1, 1], [1, 2], [1, 3], [1, 4], [1, 5]])).yaku, Rules.YAKU_NONE)
	tc.assert_eq(Rules.evaluate_hand([]).total_points, 0)

# --- incidental completion ---

func _test_incidental_none(tc) -> void:
	var hand5 = _hand([[1, 4], [2, 5], [3, 6], [1, 4], [2, 5]])
	var face_up = [Tile.new(99, 6, 6)]
	var res = Rules.best_incidental(hand5, face_up)
	tc.assert_eq(res.yaku, Rules.YAKU_NONE)
	tc.assert_eq(res.total_points, 0)
	tc.assert_eq(res.used_tile_id, -1)

func _test_incidental_star(tc) -> void:
	var hand5 = _hand([[1, 6], [2, 6], [3, 6], [4, 6], [1, 6]])
	var face_up = [Tile.new(99, 6, 6)]
	var res = Rules.best_incidental(hand5, face_up)
	tc.assert_eq(res.yaku, Rules.YAKU_ISSHIKI)
	tc.assert_eq(res.base_points, 1)
	tc.assert_eq(res.star_count, 1)
	tc.assert_eq(res.total_points, 2)
	tc.assert_eq(res.used_tile_id, 99)

func _test_incidental_best(tc) -> void:
	var hand5 = _hand([[1, 3], [2, 3], [3, 3], [2, 3], [1, 3]])
	var low = Tile.new(50, 3, 5)
	var high = Tile.new(51, 3, 3)
	var res = Rules.best_incidental(hand5, [low, high])
	tc.assert_eq(res.yaku, Rules.YAKU_SANREN)
	tc.assert_eq(res.total_points, 5)
	tc.assert_eq(res.used_tile_id, 51)
	var res2 = Rules.best_incidental(hand5, [high, low])
	tc.assert_eq(res2.used_tile_id, 51)
	var res_low = Rules.best_incidental(hand5, [low])
	tc.assert_eq(res_low.yaku, Rules.YAKU_ISSHIKI)
	tc.assert_eq(res_low.total_points, 2)
	tc.assert_eq(res_low.used_tile_id, 50)

func _test_incidental_no_mutation(tc) -> void:
	var hand5 = _hand([[1, 6], [2, 6], [3, 6], [4, 6], [1, 6]])
	var face_up = [Tile.new(99, 6, 6)]
	var before_ids := []
	for tile in hand5:
		before_ids.append(tile.id)
	Rules.best_incidental(hand5, face_up)
	tc.assert_eq(hand5.size(), 5)
	tc.assert_eq(face_up.size(), 1)
	var after_ids := []
	for tile in hand5:
		after_ids.append(tile.id)
	tc.assert_eq(after_ids, before_ids)

func _test_incidental_wrong_size(tc) -> void:
	var res = Rules.best_incidental(_hand([[1, 6], [2, 6], [3, 6], [4, 6]]), [Tile.new(99, 6, 6)])
	tc.assert_eq(res.yaku, Rules.YAKU_NONE)

# --- game end rules ---

func _test_end_score_10(tc) -> void:
	tc.assert_true(Rules.is_game_over([10, 0], [1, 0]))
	tc.assert_true(Rules.is_game_over([0, 12, 3], [1, 1, 1]))
	tc.assert_false(Rules.is_game_over([9, 9], [1, 1]))

func _test_end_sp_twice(tc) -> void:
	tc.assert_true(Rules.is_game_over([9, 4], [2, 2]))
	tc.assert_false(Rules.is_game_over([9, 4], [2, 1]))
	tc.assert_false(Rules.is_game_over([0, 0, 0], [2, 2, 1]))

func _test_champions_tie(tc) -> void:
	tc.assert_eq(Rules.champions([5, 5, 3]), [0, 1])
	tc.assert_eq(Rules.champions([1, 4, 4]), [1, 2])
	tc.assert_eq(Rules.champions([9, 2, 0]), [0])
