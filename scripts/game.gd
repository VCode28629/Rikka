extends RefCounted

## Core state machine for a local 2-5 player game of 六華（リッカ）, base rules only.
## Owns seats, scores, start-player (SP) rotation, hands, field and round phases.
## UI / AI / controller layers drive it; everything here works headless.

const TileScript = preload("res://scripts/tile.gd")
const Rules = preload("res://scripts/rules.gd")

enum Phase { TURN_START, DECIDE, ROUND_OVER }

var valid := false
var seats: Array = []
var scores: Array = []
var sp_counts: Array = []
var start_player: int = 0
var turn_player: int = 0
var round_number: int = 0
var hands: Array = []
var stock: Array = []
var discards: Array = []
var phase: int = Phase.ROUND_OVER
var game_over := false
var champions: Array = []
var round_result: Dictionary = {}

var rng := RandomNumberGenerator.new()
var _n_players: int = 0

func _init(seat_configs: Array, seed_value: int = -1) -> void:
	valid = false
	if seat_configs.size() < 2 or seat_configs.size() > 5:
		return
	var normalized := []
	for i in seat_configs.size():
		var cfg: Dictionary = seat_configs[i]
		var kind := str(cfg.get("type", "human"))
		if kind != "human" and kind != "ai":
			return
		var level := str(cfg.get("ai_level", "normal"))
		if kind == "ai" and not ["easy", "normal", "hard"].has(level):
			return
		normalized.append({
			"name": str(cfg.get("name", "玩家%d" % (i + 1))),
			"type": kind,
			"ai_level": level if kind == "ai" else "",
		})
	seats = normalized
	_n_players = seats.size()
	scores = []
	sp_counts = []
	for i in _n_players:
		scores.append(0)
		sp_counts.append(0)
	hands = []
	for i in _n_players:
		hands.append([])
	stock = []
	discards = []
	round_number = 0
	game_over = false
	champions = []
	round_result = {}
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	start_player = rng.randi_range(0, _n_players - 1)
	valid = true
	start_round()

func players_count() -> int:
	return _n_players

func is_valid() -> bool:
	return valid

func is_human(p: int) -> bool:
	return seats[p].type == "human"

func ai_level(p: int) -> String:
	return str(seats[p].ai_level)

func is_awaiting_draw() -> bool:
	return valid and phase == Phase.TURN_START

func is_awaiting_action() -> bool:
	return valid and phase == Phase.DECIDE

func is_round_over() -> bool:
	return valid and phase == Phase.ROUND_OVER

## Starts a new round. The first round uses the randomly chosen start player;
## later rounds rotate the start player clockwise.
func start_round() -> void:
	if not valid:
		return
	if round_number > 0:
		start_player = (start_player + 1) % _n_players
	round_number += 1
	sp_counts[start_player] += 1
	turn_player = start_player
	game_over = false
	champions = []
	round_result = {}
	var deck = Rules.create_deck()
	Rules.shuffle(deck, rng)
	hands = []
	for i in _n_players:
		hands.append([])
	for i in _n_players:
		for j in range(5):
			hands[i].append(deck.pop_back())
	stock = deck
	discards = []
	phase = Phase.TURN_START

## Draws one face-down tile from the stock into the current player's hand.
## Returns the tile, or null when the action is not legal.
func draw_from_stock():
	if not valid or phase != Phase.TURN_START or stock.is_empty():
		return null
	var tile = stock.pop_back()
	hands[turn_player].append(tile)
	phase = Phase.DECIDE
	return tile

## Takes one face-up discarded tile from the field into the current player's hand.
func draw_from_discard(tile_id: int):
	if not valid or phase != Phase.TURN_START:
		return null
	var idx = _index_of(discards, tile_id)
	if idx < 0:
		return null
	var tile = discards[idx]
	discards.remove_at(idx)
	hands[turn_player].append(tile)
	phase = Phase.DECIDE
	return tile

## Flips one tile of the current player's hand (swaps top and bottom numbers).
func flip_tile(tile_id: int) -> bool:
	if not valid or phase == Phase.ROUND_OVER:
		return false
	var idx = _index_of(hands[turn_player], tile_id)
	if idx < 0:
		return false
	hands[turn_player][idx].flip()
	return true

## Moves one tile of the current player's hand to a new index (0-based final
## position). Hand order only affects display/planning, not yaku evaluation.
## Returns true when the tile's position actually changed.
func move_hand_tile(p: int, tile_id: int, to_index: int) -> bool:
	if not valid or p != turn_player or phase == Phase.ROUND_OVER:
		return false
	if p < 0 or p >= hands.size():
		return false
	var hand: Array = hands[p]
	var from := _index_of(hand, tile_id)
	if from < 0:
		return false
	var tile = hand[from]
	hand.remove_at(from)
	var target := clampi(to_index, 0, hand.size())
	hand.insert(target, tile)
	return target != from

## Sorts the current player's hand by displayed bottom number, then top
## number, then tile id. Returns true when the operation is legal.
func sort_hand(p: int) -> bool:
	if not valid or p != turn_player or phase == Phase.ROUND_OVER:
		return false
	if p < 0 or p >= hands.size():
		return false
	var hand: Array = hands[p]
	for i in range(1, hand.size()):
		var current = hand[i]
		var j := i - 1
		while j >= 0 and _tile_before(current, hand[j]):
			hand[j + 1] = hand[j]
			j -= 1
		hand[j + 1] = current
	return true

func _tile_before(a, b) -> bool:
	if a.bottom != b.bottom:
		return a.bottom < b.bottom
	if a.top != b.top:
		return a.top < b.top
	return a.id < b.id

## Evaluates the current player's hand (only meaningful with 6 tiles).
func evaluate_current() -> Dictionary:
	if not valid:
		return Rules.evaluate_hand([])
	return Rules.evaluate_hand(hands[turn_player])

func can_declare_win() -> bool:
	if not valid or phase != Phase.DECIDE:
		return false
	return evaluate_current().yaku != Rules.YAKU_NONE

## Declares the current player's win and performs round scoring, including
## incidental completion (ついでに完成) for every other player.
func declare_win() -> bool:
	if not valid or phase != Phase.DECIDE:
		return false
	var winner := turn_player
	var hand: Array = hands[winner]
	var result := Rules.evaluate_hand(hand)
	if result.yaku == Rules.YAKU_NONE:
		return false
	var gained := []
	for i in _n_players:
		gained.append(0)
	gained[winner] = result.total_points
	var incidental := []
	for p in _n_players:
		if p == winner:
			continue
		var inc := Rules.best_incidental(hands[p], discards)
		if inc.total_points > 0:
			gained[p] += inc.total_points
			incidental.append({"player": p, "result": inc})
	for p in _n_players:
		scores[p] += gained[p]
	game_over = Rules.is_game_over(scores, sp_counts)
	champions = Rules.champions(scores) if game_over else []
	var winner_tiles := []
	for tile in hand:
		winner_tiles.append(tile.to_dict())
	round_result = {
		"round": round_number,
		"start_player": start_player,
		"winner": winner,
		"winner_result": result,
		"winner_tiles": winner_tiles,
		"incidental": incidental,
		"gained": gained,
		"scores": scores.duplicate(),
		"game_over": game_over,
		"champions": champions.duplicate(),
	}
	phase = Phase.ROUND_OVER
	return true

## Discards one tile from the current player's 6-tile hand face-up to the field
## and passes the turn clockwise. A player may discard even when able to win.
func discard(tile_id: int) -> bool:
	if not valid or phase != Phase.DECIDE:
		return false
	var hand: Array = hands[turn_player]
	var idx = _index_of(hand, tile_id)
	if idx < 0:
		return false
	var tile = hand[idx]
	hand.remove_at(idx)
	discards.append(tile)
	turn_player = (turn_player + 1) % _n_players
	phase = Phase.TURN_START
	return true

## Starts the next round after a completed round, unless the game is over.
func next_round() -> bool:
	if not valid or phase != Phase.ROUND_OVER or game_over:
		return false
	start_round()
	return true

func _index_of(arr: Array, tile_id: int) -> int:
	for i in arr.size():
		if arr[i].id == tile_id:
			return i
	return -1
