extends RefCounted

## AI players for 六華（リッカ）.
## Two decisions per turn:
##   choose_draw(game, p, level, rng)   -> {"source": "stock"} or {"source": "discard", "tile_id": id}
##   choose_action(game, p, level, rng) -> {"action": "win"} or {"action": "discard", "tile_id": id}
## The controller validates every decision and falls back to a legal move.
##
## Levels:
##   easy   - loose greedy (keeps the most common bottom, sometimes misses wins
##            or face-up tiles). Beatable.
##   normal - shanten / distance evaluation over all three yaku, takes immediate
##            wins from the field.
##   hard   - normal + star (★) bonus value, expected outs weighted by unseen
##            copies, incidental completion (ついでに完成) offense from face-up
##            field tiles, and defense against feeding opponents' incidental yaku.

const Rules = preload("res://scripts/rules.gd")
const TileScript = preload("res://scripts/tile.gd")

const LEVEL_EASY := "easy"
const LEVEL_NORMAL := "normal"
const LEVEL_HARD := "hard"

const HARD_DANGER_WEIGHT := 6.0
const HARD_INCIDENTAL_WEIGHT := 1.5
const HARD_STAR_WEIGHT := 2.5
const HARD_OUTS_WEIGHT := 1.0
const HARD_FACE_UP_MARGIN := 0.75

# ---------------------------------------------------------------------------
# Public decisions
# ---------------------------------------------------------------------------

static func choose_draw(game, p: int, level: String, rng: RandomNumberGenerator) -> Dictionary:
	var hand: Array = game.hands[p]
	if hand.size() != 5:
		if not game.stock.is_empty() or game.discards.is_empty():
			return {"source": "stock"}
		return {"source": "discard", "tile_id": game.discards[0].id}
	match level:
		LEVEL_EASY:
			return _choose_draw_easy(game, p, hand, rng)
		LEVEL_HARD:
			return _choose_draw_hard(game, p, hand, rng)
		_:
			return _choose_draw_normal(game, p, hand, rng)

static func choose_action(game, p: int, level: String, rng: RandomNumberGenerator) -> Dictionary:
	var hand: Array = game.hands[p]
	if hand.size() != 6:
		if hand.size() > 0:
			return {"action": "discard", "tile_id": hand[hand.size() - 1].id}
		return {"action": "discard", "tile_id": -1}
	if level == LEVEL_EASY:
		return _choose_action_easy(game, p, hand, rng)
	if game.can_declare_win():
		return {"action": "win"}
	if level == LEVEL_HARD:
		return _choose_action_hard(game, p, hand, rng)
	return _choose_action_normal(hand, rng)

# ---------------------------------------------------------------------------
# Hand analysis: shanten (tiles away from tenpai, 0 = one draw from winning)
# plus the tile kinds that would complete the hand.
# ---------------------------------------------------------------------------

## Canonical tile-type key for the unordered pair {a,b}. Keys use base 8 so
## they decode with bit operations: lo = key >> 3, hi = key & 7 (1 <= lo <= hi <= 6).
static func type_key(a: int, b: int) -> int:
	return mini(a, b) * 8 + maxi(a, b)

static func tile_key(tile) -> int:
	return type_key(tile.top, tile.bottom)

static func _key_is_double(key: int) -> bool:
	return (key >> 3) == (key & 7)

static func analyze_hand(tiles: Array) -> Dictionary:
	var stars := 0
	var counts := {}
	for tile in tiles:
		var k := tile_key(tile)
		counts[k] = int(counts.get(k, 0)) + 1
		if tile.is_star():
			stars += 1
	if tiles.size() != 5:
		return {
			"stars": stars,
			"shanten": {"isshiki": 5, "sanren": 5, "rikka": 5},
			"completions": {},
			"counts": counts,
		}
	var contain := [0, 0, 0, 0, 0, 0, 0]
	var tops := [{}]
	for b in range(1, 7):
		tops.append({})
	for tile in tiles:
		var a: int = tile.top
		var b: int = tile.bottom
		contain[a] += 1
		tops[a][b] = true
		if b != a:
			contain[b] += 1
			tops[b][a] = true
	var max_contain := 0
	for b in range(1, 7):
		if contain[b] > max_contain:
			max_contain = contain[b]
	var iss_shanten := 5 - max_contain
	var iss_bottoms := []
	if iss_shanten == 0:
		for b in range(1, 7):
			if contain[b] == 5:
				iss_bottoms.append(b)
	var max_distinct := 0
	for b in range(1, 7):
		if tops[b].size() > max_distinct:
			max_distinct = tops[b].size()
	var rikka_shanten := 5 - max_distinct
	var rikka_keys := []
	if rikka_shanten == 0:
		for b in range(1, 7):
			if tops[b].size() == 5:
				for t in range(1, 7):
					if not tops[b].has(t):
						rikka_keys.append(type_key(b, t))
	var san_info := _sanren_analysis(counts)
	var matched: int = san_info["matched"]
	var sanren_shanten := 5 - matched
	var sanren_keys: Array = []
	if sanren_shanten == 0:
		sanren_keys = san_info["missing_keys"]
	var completions := {}
	for b in iss_bottoms:
		for x in range(1, 7):
			var key := type_key(b, x)
			var pts := 1 + stars + (1 if _key_is_double(key) else 0)
			if pts > int(completions.get(key, 0)):
				completions[key] = pts
	for key in rikka_keys:
		var pts_rikka := 6 + stars + (1 if _key_is_double(key) else 0)
		if pts_rikka > int(completions.get(key, 0)):
			completions[key] = pts_rikka
	for key in sanren_keys:
		var pts_sanren := 3 + stars + (1 if _key_is_double(key) else 0)
		if pts_sanren > int(completions.get(key, 0)):
			completions[key] = pts_sanren
	return {
		"stars": stars,
		"shanten": {"isshiki": iss_shanten, "sanren": sanren_shanten, "rikka": rikka_shanten},
		"completions": completions,
		"counts": counts,
	}

## Returns {"isshiki": shanten, "sanren": shanten, "rikka": shanten} for a 5-tile hand.
static func distances(tiles: Array) -> Dictionary:
	return analyze_hand(tiles)["shanten"]

## Exact maximum matching of the hand's tile types against two 3-tile runs
## (each run: one bottom value, three consecutive tops). Also collects the
## missing tile type for every run pair that matches 5 of 6 slots (tenpai).
static func _sanren_analysis(counts: Dictionary) -> Dictionary:
	var runs := []
	for b in range(1, 7):
		for start in range(1, 5):
			var keys := [
				type_key(b, start), type_key(b, start + 1), type_key(b, start + 2),
			]
			var fill := 0
			for k in keys:
				if counts.has(k):
					fill += 1
			runs.append({"keys": keys, "fill": fill})
	# Insertion sort by fill descending (small fixed list, avoids lambdas).
	for i in range(1, runs.size()):
		var current = runs[i]
		var j := i - 1
		while j >= 0 and int(runs[j]["fill"]) < int(current["fill"]):
			runs[j + 1] = runs[j]
			j -= 1
		runs[j + 1] = current
	var best := 0
	var missing := {}
	for i in range(runs.size()):
		if int(runs[i]["fill"]) * 2 < best:
			break
		for j in range(i, runs.size()):
			if int(runs[i]["fill"]) + int(runs[j]["fill"]) < best:
				break
			var need := {}
			for k in runs[i]["keys"]:
				need[k] = int(need.get(k, 0)) + 1
			for k in runs[j]["keys"]:
				need[k] = int(need.get(k, 0)) + 1
			var matched := 0
			var missing_key := -1
			for k in need:
				var have: int = int(counts.get(k, 0))
				var want: int = int(need[k])
				matched += mini(want, have)
				if want > have:
					missing_key = int(k)
			if matched > best:
				best = matched
				missing = {}
				if matched == 5 and missing_key >= 0:
					missing[missing_key] = true
			elif matched == best and matched == 5 and missing_key >= 0:
				missing[missing_key] = true
	return {"matched": best, "missing_keys": missing.keys()}

# ---------------------------------------------------------------------------
# Normal level: shanten / distance
# ---------------------------------------------------------------------------

static func _normal_value(info: Dictionary) -> float:
	var sh: Dictionary = info["shanten"]
	var v_iss := 2.0 - 12.0 * float(sh["isshiki"])
	var v_san := 6.0 - 12.0 * float(sh["sanren"])
	var v_rik := 12.0 - 12.0 * float(sh["rikka"])
	return max(v_iss, max(v_san, v_rik))

static func _best_after_draw_normal(six: Array) -> float:
	var best := -INF
	for i in range(six.size()):
		var rest := six.duplicate()
		rest.remove_at(i)
		var value := _normal_value(analyze_hand(rest))
		if value > best:
			best = value
	return best

static func _choose_action_normal(hand: Array, rng: RandomNumberGenerator) -> Dictionary:
	var best_value := -INF
	var best_ids := []
	for i in range(hand.size()):
		var rest := hand.duplicate()
		rest.remove_at(i)
		var value := _normal_value(analyze_hand(rest))
		if value > best_value + 0.0001:
			best_value = value
			best_ids = [hand[i].id]
		elif absf(value - best_value) <= 0.0001:
			best_ids.append(hand[i].id)
	var chosen: int = best_ids[rng.randi_range(0, best_ids.size() - 1)]
	return {"action": "discard", "tile_id": chosen}

static func _choose_draw_normal(game, p: int, hand: Array, rng: RandomNumberGenerator) -> Dictionary:
	var own_info := analyze_hand(hand)
	var own_completions: Dictionary = own_info["completions"]
	for tile in game.discards:
		if own_completions.has(tile_key(tile)):
			return {"source": "discard", "tile_id": tile.id}
	var base_value := _normal_value(own_info)
	var best_tile = null
	var best_value := base_value + 0.001
	var seen := {}
	for tile in game.discards:
		var key := tile_key(tile)
		if seen.has(key):
			continue
		seen[key] = true
		var six := hand.duplicate()
		six.append(tile)
		var value := _best_after_draw_normal(six)
		if value > best_value:
			best_value = value
			best_tile = tile
	if best_tile != null:
		return {"source": "discard", "tile_id": best_tile.id}
	if not game.stock.is_empty():
		return {"source": "stock"}
	if not game.discards.is_empty():
		return {"source": "discard", "tile_id": game.discards[0].id}
	return {"source": "stock"}

# ---------------------------------------------------------------------------
# Easy level: loose greedy
# ---------------------------------------------------------------------------

static func _choose_draw_easy(game, p: int, hand: Array, rng: RandomNumberGenerator) -> Dictionary:
	var info := analyze_hand(hand)
	var completions: Dictionary = info["completions"]
	var win_tiles := []
	for tile in game.discards:
		if completions.has(tile_key(tile)):
			win_tiles.append(tile)
	if win_tiles.size() > 0 and rng.randf() < 0.6:
		var chosen = win_tiles[rng.randi_range(0, win_tiles.size() - 1)]
		return {"source": "discard", "tile_id": chosen.id}
	if not game.stock.is_empty():
		if game.discards.is_empty() or rng.randf() < 0.85:
			return {"source": "stock"}
	if game.discards.is_empty():
		return {"source": "stock"}
	var tile = game.discards[rng.randi_range(0, game.discards.size() - 1)]
	return {"source": "discard", "tile_id": tile.id}

static func _choose_action_easy(game, p: int, hand: Array, rng: RandomNumberGenerator) -> Dictionary:
	if game.can_declare_win() and rng.randf() < 0.9:
		return {"action": "win"}
	var contain := [0, 0, 0, 0, 0, 0, 0]
	for tile in hand:
		contain[tile.top] += 1
		if tile.bottom != tile.top:
			contain[tile.bottom] += 1
	var best_bottom := 1
	var best_count := 0
	for b in range(1, 7):
		if contain[b] > best_count:
			best_count = contain[b]
			best_bottom = b
	var junk := []
	for tile in hand:
		if tile.top != best_bottom and tile.bottom != best_bottom:
			junk.append(tile)
	if junk.size() > 0 and rng.randf() < 0.7:
		var chosen = junk[rng.randi_range(0, junk.size() - 1)]
		return {"action": "discard", "tile_id": chosen.id}
	var fallback = hand[rng.randi_range(0, hand.size() - 1)]
	return {"action": "discard", "tile_id": fallback.id}

# ---------------------------------------------------------------------------
# Hard level: stars, expected outs, incidental offense and defense
# ---------------------------------------------------------------------------

static func _make_context(game, p: int) -> Dictionary:
	var opponents := []
	for q in range(game.players_count()):
		if q == p:
			continue
		opponents.append(analyze_hand(game.hands[q]))
	var field_keys := {}
	for tile in game.discards:
		field_keys[tile_key(tile)] = true
	var unseen := {}
	for a in range(1, 7):
		for b in range(a, 7):
			unseen[type_key(a, b)] = 2
	for tile in game.hands[p]:
		var k := tile_key(tile)
		unseen[k] = maxi(0, int(unseen.get(k, 0)) - 1)
	for tile in game.discards:
		var k2 := tile_key(tile)
		unseen[k2] = maxi(0, int(unseen.get(k2, 0)) - 1)
	return {"opponents": opponents, "field_keys": field_keys, "unseen": unseen}

## Value of a 5-tile hand for the hard AI. Public so tests can inspect the
## effect of star bonus and face-up field tiles on the evaluation.
static func hard_hand_value(hand5: Array, game, p: int) -> float:
	var ctx := _make_context(game, p)
	var field_keys: Dictionary = ctx["field_keys"]
	return _hard_value(hand5, ctx, field_keys)

static func _hard_value(hand5: Array, ctx: Dictionary, field_keys: Dictionary) -> float:
	var info := analyze_hand(hand5)
	var value := _normal_value(info)
	value += float(info["stars"]) * HARD_STAR_WEIGHT
	var completions: Dictionary = info["completions"]
	var unseen: Dictionary = ctx["unseen"]
	var outs_ev := 0.0
	var inc_best := 0.0
	for k in completions:
		var points := float(completions[k])
		outs_ev += float(int(unseen.get(k, 0))) * points
		if field_keys.has(k) and points > inc_best:
			inc_best = points
	value += outs_ev * HARD_OUTS_WEIGHT + inc_best * HARD_INCIDENTAL_WEIGHT
	return value

## Points an opponent would collect incidentally if this tile type were added
## to the face-up field (sum over every opponent whose 5-tile hand completes).
static func _danger_for_key(key: int, ctx: Dictionary) -> float:
	var danger := 0.0
	for info in ctx["opponents"]:
		var completions: Dictionary = info["completions"]
		if completions.has(key):
			danger += float(completions[key])
	return danger

static func _choose_action_hard(game, p: int, hand: Array, rng: RandomNumberGenerator) -> Dictionary:
	var ctx := _make_context(game, p)
	var field_keys: Dictionary = ctx["field_keys"]
	var best_id: int = hand[0].id
	var best_value := -INF
	for i in range(hand.size()):
		var tile = hand[i]
		var rest := hand.duplicate()
		rest.remove_at(i)
		var value := _hard_value(rest, ctx, field_keys) - HARD_DANGER_WEIGHT * _danger_for_key(tile_key(tile), ctx)
		if value > best_value + 0.0001:
			best_value = value
			best_id = tile.id
	return {"action": "discard", "tile_id": best_id}

static func _best_after_draw_hard(six: Array, ctx: Dictionary) -> float:
	var field_keys: Dictionary = ctx["field_keys"]
	var best := -INF
	for i in range(six.size()):
		var tile = six[i]
		var rest := six.duplicate()
		rest.remove_at(i)
		var value := _hard_value(rest, ctx, field_keys) - HARD_DANGER_WEIGHT * _danger_for_key(tile_key(tile), ctx)
		if value > best:
			best = value
	return best

static func _sample_stock_value(game, p: int, hand: Array, ctx: Dictionary, rng: RandomNumberGenerator) -> float:
	var unseen: Dictionary = ctx["unseen"]
	var keys := []
	var weights := []
	var total := 0
	for k in unseen:
		var c: int = int(unseen[k])
		if c > 0:
			keys.append(k)
			weights.append(c)
			total += c
	if total <= 0:
		return -INF
	var sum := 0.0
	var samples := 2
	for s in range(samples):
		var roll := rng.randi_range(1, total)
		var acc := 0
		var chosen: int = int(keys[0])
		for i in range(keys.size()):
			acc += int(weights[i])
			if roll <= acc:
				chosen = int(keys[i])
				break
		var probe = TileScript.new(-700 - s, chosen >> 3, chosen & 7)
		var six := hand.duplicate()
		six.append(probe)
		sum += _best_after_draw_hard(six, ctx)
	return sum / float(samples)

static func _choose_draw_hard(game, p: int, hand: Array, rng: RandomNumberGenerator) -> Dictionary:
	var own_info := analyze_hand(hand)
	var own_completions: Dictionary = own_info["completions"]
	for tile in game.discards:
		if own_completions.has(tile_key(tile)):
			return {"source": "discard", "tile_id": tile.id}
	var ctx := _make_context(game, p)
	var best_tile = null
	var best_value := -INF
	var seen := {}
	for tile in game.discards:
		var key := tile_key(tile)
		if seen.has(key):
			continue
		seen[key] = true
		var six := hand.duplicate()
		six.append(tile)
		var value := _best_after_draw_hard(six, ctx)
		if value > best_value:
			best_value = value
			best_tile = tile
	if game.stock.is_empty():
		if best_tile != null:
			return {"source": "discard", "tile_id": best_tile.id}
		return {"source": "stock"}
	var stock_value := _sample_stock_value(game, p, hand, ctx, rng)
	if best_tile != null and best_value > stock_value + HARD_FACE_UP_MARGIN:
		return {"source": "discard", "tile_id": best_tile.id}
	return {"source": "stock"}
