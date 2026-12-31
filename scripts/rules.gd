extends RefCounted

## Pure rule engine for 六華（リッカ） base rules.
## No scene tree dependencies so it can be tested headless and reused by AI/UI.

const TileScript = preload("res://scripts/tile.gd")

const YAKU_NONE := "none"
const YAKU_ISSHIKI := "isshiki"
const YAKU_SANREN := "sanren"
const YAKU_RIKKA := "rikka"

const BASE_POINTS := {
	YAKU_NONE: 0,
	YAKU_ISSHIKI: 1,
	YAKU_SANREN: 3,
	YAKU_RIKKA: 6,
}

const YAKU_NAMES := {
	YAKU_NONE: "役なし",
	YAKU_ISSHIKI: "一色（イッシキ）",
	YAKU_SANREN: "三連（サンレン）",
	YAKU_RIKKA: "六華（リッカ）",
}

const WIN_SCORE := 10
const MAX_STARTS_PER_PLAYER := 2

## Returns 42 tiles: every unordered pair 1<=a<=b<=6 twice (21 kinds x 2).
static func create_deck() -> Array:
	var deck := []
	var next_id := 0
	for a in range(1, 7):
		for b in range(a, 7):
			deck.append(TileScript.new(next_id, a, b))
			next_id += 1
			deck.append(TileScript.new(next_id, a, b))
			next_id += 1
	return deck

## In-place Fisher-Yates shuffle driven by the given RandomNumberGenerator.
static func shuffle(deck: Array, rng: RandomNumberGenerator) -> void:
	for i in range(deck.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = deck[i]
		deck[i] = deck[j]
		deck[j] = tmp

static func count_stars(tiles: Array) -> int:
	var stars := 0
	for tile in tiles:
		if tile.is_star():
			stars += 1
	return stars

## Evaluates a 6-tile hand over every orientation of its tiles and returns the
## best yaku with star bonus. Result fields: yaku, base_points, star_count,
## total_points, display_name.
static func evaluate_hand(tiles: Array) -> Dictionary:
	var stars := count_stars(tiles)
	if tiles.size() != 6:
		return _make_result(YAKU_NONE, stars)
	if _is_rikka(tiles):
		return _make_result(YAKU_RIKKA, stars)
	if _is_sanren(tiles):
		return _make_result(YAKU_SANREN, stars)
	if _candidate_bottoms(tiles).size() > 0:
		return _make_result(YAKU_ISSHIKI, stars)
	return _make_result(YAKU_NONE, stars)

## Checks whether the given 5-tile hand can complete a yaku by borrowing any
## single face-up field tile (ついでに完成). The borrowed tile is not removed
## or modified. Returns the best result plus "used_tile_id" (-1 when none).
static func best_incidental(hand5: Array, face_up_tiles: Array) -> Dictionary:
	var best := _make_result(YAKU_NONE, 0)
	best["used_tile_id"] = -1
	if hand5.size() != 5:
		return best
	for tile in face_up_tiles:
		var six := hand5.duplicate()
		six.append(tile)
		var res := evaluate_hand(six)
		if res.total_points > best.total_points:
			best = res.duplicate()
			best["used_tile_id"] = tile.id
	return best

## True when the game should end after scoring: someone has >= 10 points or
## every player has been start player twice.
static func is_game_over(scores: Array, sp_counts: Array) -> bool:
	for score in scores:
		if score >= WIN_SCORE:
			return true
	for count in sp_counts:
		if count < MAX_STARTS_PER_PLAYER:
			return false
	return true

## Indices of players sharing the highest score (co-champions on a tie).
static func champions(scores: Array) -> Array:
	var best := -1
	for score in scores:
		if score > best:
			best = score
	var out := []
	for i in scores.size():
		if scores[i] == best:
			out.append(i)
	return out

# --- internals ---

static func _make_result(yaku: String, stars: int) -> Dictionary:
	var base: int = BASE_POINTS.get(yaku, 0)
	var total := 0
	if yaku != YAKU_NONE:
		total = base + stars
	return {
		"yaku": yaku,
		"base_points": base,
		"star_count": stars,
		"total_points": total,
		"display_name": YAKU_NAMES.get(yaku, "役なし"),
	}

## Given a tile and a chosen bottom value, returns the number on its top side,
## or 0 when the tile has no side equal to the bottom value.
static func _top_for_bottom(tile, bottom: int) -> int:
	if tile.top == bottom:
		return tile.bottom
	if tile.bottom == bottom:
		return tile.top
	return 0

## Values that can be the common bottom of every tile in the group.
static func _candidate_bottoms(group: Array) -> Array:
	var out := []
	for bottom in range(1, 7):
		var ok := true
		for tile in group:
			if tile.top != bottom and tile.bottom != bottom:
				ok = false
				break
		if ok:
			out.append(bottom)
	return out

static func _is_rikka(tiles: Array) -> bool:
	for bottom in _candidate_bottoms(tiles):
		var seen := 0
		var ok := true
		for tile in tiles:
			var top_value := _top_for_bottom(tile, bottom)
			if top_value < 1 or top_value > 6:
				ok = false
				break
			var bit := 1 << (top_value - 1)
			if seen & bit != 0:
				ok = false
				break
			seen |= bit
		if ok and seen == 0b111111:
			return true
	return false

static func _is_run(group: Array, bottom: int) -> bool:
	var tops := []
	for tile in group:
		var top_value := _top_for_bottom(tile, bottom)
		if top_value == 0:
			return false
		tops.append(top_value)
	tops.sort()
	return tops[1] == tops[0] + 1 and tops[2] == tops[0] + 2

static func _partition_is_sanren(tiles: Array, first: Array) -> bool:
	var second := []
	for i in range(6):
		if not first.has(i):
			second.append(tiles[i])
	var group1 := []
	for i in first:
		group1.append(tiles[i])
	for bottom1 in _candidate_bottoms(group1):
		if not _is_run(group1, bottom1):
			continue
		for bottom2 in _candidate_bottoms(second):
			if _is_run(second, bottom2):
				return true
	return false

## All unordered partitions of 6 tiles into two groups of 3.
const TRIPLE_SPLITS := [
	[0, 1, 2], [0, 1, 3], [0, 1, 4], [0, 1, 5],
	[0, 2, 3], [0, 2, 4], [0, 2, 5],
	[0, 3, 4], [0, 3, 5], [0, 4, 5],
]

static func _is_sanren(tiles: Array) -> bool:
	for split in TRIPLE_SPLITS:
		if _partition_is_sanren(tiles, split):
			return true
	return false
