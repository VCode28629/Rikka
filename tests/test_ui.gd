extends RefCounted

## Tests for the 2D UI layer. The main scene is instantiated headless and driven
## through its public UI methods (same methods wired to buttons/signals).

const Tile = preload("res://scripts/tile.gd")
const Rules = preload("res://scripts/rules.gd")
const TileViewScript = preload("res://scripts/ui/tile_view.gd")

var _tv_clicks: Array = []
var _tv_drops: Array = []

func _on_tv_click(id: int) -> void:
	_tv_clicks.append(id)

func _on_tv_drop(dragged_id: int, target_id: int, drop_right: bool) -> void:
	_tv_drops.append([dragged_id, target_id, drop_right])

func _configs(kinds: Array) -> Array:
	var out := []
	var human_n := 0
	var ai_n := 0
	for i in kinds.size():
		var k: String = kinds[i]
		if k == "human":
			human_n += 1
			out.append({"name": "玩家%d" % human_n, "type": "human"})
		else:
			ai_n += 1
			out.append({"name": "AI %d" % ai_n, "type": "ai", "ai_level": k})
	return out

func _make_main():
	var scene = load("res://scenes/main.tscn")
	var main = scene.instantiate()
	var tree = Engine.get_main_loop()
	tree.root.add_child(main)
	return main

func _free_main(main) -> void:
	var tree = Engine.get_main_loop()
	if main.get_parent() != null:
		main.get_parent().remove_child(main)
	main.free()

func _tiles(pairs: Array, base_id: int = 500) -> Array:
	var out := []
	for i in pairs.size():
		out.append(Tile.new(base_id + i, pairs[i][0], pairs[i][1]))
	return out

func _rikka_hand(base_id: int = 600) -> Array:
	return _tiles([[1, 4], [2, 4], [3, 4], [4, 4], [5, 4], [6, 4]], base_id)

func _start_with_human_sp0(main, kinds: Array) -> bool:
	var configs = _configs(kinds)
	for seed_value in range(1, 400):
		if not main.ui_start_game(configs, seed_value):
			return false
		if main.controller.game.start_player == 0:
			return true
	return false

func _tree_contains_text(root, needle: String) -> bool:
	var stack = [root]
	while stack.size() > 0:
		var node = stack.pop_back()
		if node is Label and needle in node.text:
			return true
		if node is Button and needle in node.text:
			return true
		if node is RichTextLabel and needle in node.text:
			return true
		for child in node.get_children():
			stack.append(child)
	return false

func run(t) -> void:
	t.suite("main menu and setup")
	t.test("main scene starts on the simplified Chinese main menu", _test_main_menu)
	t.test("setup presets produce the expected seat configurations", _test_setup_presets)
	t.test("setup rejects zero human seats and names seats by type", _test_setup_validation)

	t.suite("table UI human actions")
	t.test("human draws from stock, selects/flips twice, discards, then AI acts", _test_human_draw_flip_discard)
	t.test("human draws a face-up field tile by clicking it", _test_human_draw_face_up)
	t.test("human declares a win and the settlement panel shows full details", _test_declare_and_settlement)
	t.test("hot-seat handoff overlay hides hands and blocks actions until acknowledged", _test_hotseat_handoff)

	t.suite("interaction polish")
	t.test("setup preset buttons reflect the active preset and clear on manual edits", _test_setup_preset_highlight)
	t.test("hand tiles can be selected, flipped, moved, sorted, dragged and keyboard-controlled", _test_ui_hand_arrangement_and_shortcuts)
	t.test("evaluation feedback and action button states follow the hand", _test_ui_evaluation_feedback)
	t.test("tile view reports tooltips, emits clicks on release and supports drag and drop", _test_tile_view_interactions)
	t.test("action log groups each player's turn into separate blocks with a larger font", _test_log_blocks_group_and_font)
	t.test("dragging a hand tile hides the original slot and restores it after drag end", _test_drag_hides_original_tile)

	t.suite("full UI-driven games")
	t.test("a UI-driven 2-player game finishes, shows the final result and rematch/menu work", _test_full_game_ui_driven)
	t.test("a UI-driven 5-seat hot-seat round works through handoffs and settlement", _test_hotseat_round_ui_driven)

# --- menu and setup ---

func _test_setup_preset_highlight(tc) -> void:
	var main = _make_main()
	main.ui_show_setup()
	tc.assert_eq(main.ui_selected_preset(), "solo_1", "default setup matches the 1 human + 1 AI preset")
	main.ui_select_preset("solo_2")
	tc.assert_eq(main.ui_selected_preset(), "solo_2")
	tc.assert_eq(main.ui_seat_configs().size(), 3)
	main.ui_set_seat_count(4)
	tc.assert_eq(main.ui_selected_preset(), "", "manual count change clears preset highlight")
	main.ui_select_preset("hotseat_3")
	tc.assert_eq(main.ui_selected_preset(), "hotseat_3")
	main.ui_set_seat_type(0, "ai")
	tc.assert_eq(main.ui_selected_preset(), "", "manual seat type change clears preset highlight")
	main.ui_select_preset("solo_4")
	main.ui_set_seat_ai_level(1, "hard")
	tc.assert_eq(main.ui_selected_preset(), "", "manual AI level change clears preset highlight")
	main.ui_select_preset("solo_1")
	main.ui_set_seat_type(1, "human")
	tc.assert_eq(main.ui_selected_preset(), "")
	_free_main(main)

func _test_ui_hand_arrangement_and_shortcuts(tc) -> void:
	var main = _make_main()
	tc.assert_true(_start_with_human_sp0(main, ["human", "normal"]))
	var game = main.controller.game
	var ids := []
	for tile in game.hands[0]:
		ids.append(tile.id)
	tc.assert_eq(main.ui_visible_hand_ids().size(), 5)
	tc.assert_contains(main.ui_eval_label_text(), "摸牌")
	# Before drawing: selection, flip, move and sort are usable.
	main.ui_hand_tile_clicked(ids[0])
	tc.assert_eq(main.ui_selected_tile_id(), ids[0])
	tc.assert_true(main.ui_action_enabled("flip"))
	tc.assert_true(main.ui_action_enabled("sort"))
	tc.assert_false(main.ui_action_enabled("left"), "first tile cannot move left")
	tc.assert_true(main.ui_action_enabled("right"))
	tc.assert_false(main.ui_action_enabled("discard"), "must draw before discarding")
	tc.assert_false(main.ui_action_enabled("declare"))
	var tile0 = game.hands[0][0]
	var old_top = tile0.top
	var old_bottom = tile0.bottom
	main.ui_flip_selected()
	tc.assert_eq(tile0.top, old_bottom, "flip works before drawing")
	main.ui_hand_tile_clicked(ids[0])
	tc.assert_eq(tile0.top, old_top, "second click flips back")
	main.ui_move_selected_right()
	tc.assert_eq(game.hands[0][1].id, ids[0])
	tc.assert_eq(main.ui_selected_tile_id(), ids[0])
	main.ui_move_selected_left()
	tc.assert_eq(game.hands[0][0].id, ids[0])
	for i in 4:
		main.ui_move_selected_right()
	tc.assert_eq(game.hands[0][4].id, ids[0])
	tc.assert_false(main.ui_action_enabled("right"), "last tile cannot move right")
	# Sorting a crafted unsorted hand in TURN_START.
	game.hands[0] = [
		Tile.new(901, 2, 5), Tile.new(902, 1, 3), Tile.new(903, 5, 5),
		Tile.new(904, 1, 1), Tile.new(905, 3, 4),
	]
	main.ui_refresh()
	main.ui_sort_hand()
	var sorted_ids := []
	for tile in game.hands[0]:
		sorted_ids.append(tile.id)
	tc.assert_eq(sorted_ids, [904, 902, 905, 901, 903])
	# Draw and drag-drop reorder (6 tiles).
	main.ui_stock_clicked()
	tc.assert_eq(game.hands[0].size(), 6)
	tc.assert_eq(main.ui_visible_hand_ids().size(), 6)
	var hand_ids = main.ui_visible_hand_ids()
	var dragged_id = hand_ids[5]
	var target_id = hand_ids[1]
	main.ui_hand_tile_dropped(dragged_id, target_id, false)
	var nach = main.ui_visible_hand_ids()
	tc.assert_eq(nach[1], dragged_id, "drop on left half inserts before the target")
	tc.assert_eq(main.ui_selected_tile_id(), dragged_id, "dragged tile becomes selected")
	var drag2 = nach[0]
	var target2 = nach[2]
	main.ui_hand_tile_dropped(drag2, target2, true)
	var nach2 = main.ui_visible_hand_ids()
	tc.assert_eq(nach2, [nach[1], nach[2], drag2, nach[3], nach[4], nach[5]], "drop on right half inserts after the target")
	var before_same = main.ui_visible_hand_ids()
	main.ui_hand_tile_dropped(drag2, drag2, false)
	tc.assert_eq(main.ui_visible_hand_ids(), before_same, "drop on itself is a no-op")
	# Keyboard: select first tile, RIGHT, LEFT, F, ESC.
	var first_id = main.ui_visible_hand_ids()[0]
	main.ui_hand_tile_clicked(first_id)
	tc.assert_eq(main.ui_selected_tile_id(), first_id)
	var right_ev := InputEventKey.new()
	right_ev.keycode = KEY_RIGHT
	right_ev.pressed = true
	main._unhandled_input(right_ev)
	tc.assert_eq(main.ui_visible_hand_ids()[1], first_id, "RIGHT moves the selected tile")
	var left_ev := InputEventKey.new()
	left_ev.keycode = KEY_LEFT
	left_ev.pressed = true
	main._unhandled_input(left_ev)
	tc.assert_eq(main.ui_visible_hand_ids()[0], first_id, "LEFT moves it back")
	var flip_tile = game.hands[0][0]
	var ft = flip_tile.top
	var fb = flip_tile.bottom
	var f_ev := InputEventKey.new()
	f_ev.keycode = KEY_F
	f_ev.pressed = true
	main._unhandled_input(f_ev)
	tc.assert_eq(flip_tile.top, fb, "F flips the selected tile")
	tc.assert_eq(flip_tile.bottom, ft)
	var esc_ev := InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	main._unhandled_input(esc_ev)
	tc.assert_eq(main.ui_selected_tile_id(), -1, "ESC clears the selection")
	# Discarding after arranging still ends the turn normally.
	main.ui_hand_tile_clicked(main.ui_visible_hand_ids()[5])
	main.ui_discard_selected()
	tc.assert_eq(game.turn_player, 1)
	_free_main(main)

func _test_ui_evaluation_feedback(tc) -> void:
	var main = _make_main()
	tc.assert_true(_start_with_human_sp0(main, ["human", "normal"]))
	tc.assert_contains(main.ui_eval_label_text(), "摸牌")
	main.ui_stock_clicked()
	var game = main.controller.game
	game.hands[0] = _rikka_hand(600)
	main.ui_refresh()
	tc.assert_contains(main.ui_eval_label_text(), "六華（リッカ）")
	tc.assert_contains(main.ui_eval_label_text(), "7")
	tc.assert_contains(main.ui_declare_button_text(), "7")
	tc.assert_true(main.ui_action_enabled("declare"))
	game.hands[0] = _tiles([[1, 1], [3, 3], [5, 5], [2, 4], [2, 6], [2, 6]], 800)
	main.ui_refresh()
	tc.assert_contains(main.ui_eval_label_text(), "未组成役")
	tc.assert_false(main.ui_action_enabled("declare"))
	tc.assert_eq(main.ui_declare_button_text(), "宣言和了")
	_free_main(main)

func _test_log_blocks_group_and_font(tc) -> void:
	var main = _make_main()
	tc.assert_true(_start_with_human_sp0(main, ["human", "normal"]))
	var blocks = main.ui_log_blocks()
	tc.assert_eq(blocks.size(), 1, "only the round start line at first")
	tc.assert_eq(blocks[0].actor, -1, "round start is a system block")
	tc.assert_eq(blocks[0].lines.size(), 1)
	# Human draws and discards: both lines belong to the same 玩家1 block.
	main.ui_stock_clicked()
	var id = main.ui_visible_hand_ids()[0]
	main.ui_hand_tile_clicked(id)
	main.ui_discard_selected()
	blocks = main.ui_log_blocks()
	tc.assert_eq(blocks.size(), 2, "system line + one 玩家1 block")
	tc.assert_eq(blocks[1].actor, 0)
	tc.assert_eq(blocks[1].lines.size(), 2, "draw and discard are grouped in one block")
	tc.assert_contains(blocks[1].lines[0], "从牌堆摸牌")
	tc.assert_contains(blocks[1].lines[1], "打出")
	# AI turn gets its own separate block.
	main.ui_step_ai_now()
	if not main.controller.game.is_round_over():
		blocks = main.ui_log_blocks()
		tc.assert_eq(blocks.size(), 3, "AI turn is a separate block")
		tc.assert_eq(blocks[2].actor, 1)
		tc.assert_eq(blocks[2].lines.size(), 2)
		tc.assert_contains(blocks[2].lines[0], "AI 1")
		tc.assert_contains(blocks[2].lines[1], "打出")
	# Rendered log: one child per block, spaced apart, larger font.
	tc.assert_eq(main._log_box.get_child_count(), blocks.size(), "one rendered child per block")
	tc.assert_true(main._log_box.get_theme_constant("separation") >= 6, "log blocks are spaced apart")
	var sizes = _collect_label_font_sizes(main._log_box)
	tc.assert_true(sizes.size() > 0, "log contains labels")
	var has14 := false
	for s in sizes:
		tc.assert_true(s >= 13, "log font size raised (got %d)" % s)
		if s >= 14:
			has14 = true
	tc.assert_true(has14, "log entry font size is at least 14")
	# Player blocks are panels with a colored accent; the system block is plain.
	tc.assert_true(main._log_box.get_child(0) is Label, "system block uses a plain label")
	if blocks.size() >= 2:
		tc.assert_true(main._log_box.get_child(1) is PanelContainer, "player block is a styled panel")
	var rendered = main.ui_log_text()
	tc.assert_contains(rendered, "玩家1")
	tc.assert_contains(rendered, "从牌堆摸牌")
	_free_main(main)

func _collect_label_font_sizes(node) -> Array:
	var out := []
	var stack = [node]
	while stack.size() > 0:
		var n = stack.pop_back()
		if n is Label:
			out.append(n.get_theme_font_size("font_size"))
		for c in n.get_children():
			stack.append(c)
	return out

func _test_drag_hides_original_tile(tc) -> void:
	var main = _make_main()
	tc.assert_true(_start_with_human_sp0(main, ["human", "normal"]))
	main.ui_stock_clicked()
	tc.assert_eq(main.ui_visible_hand_ids().size(), 6)
	var row = main._hand_row
	tc.assert_eq(row.get_child_count(), 6)
	var source = row.get_child(0)
	var target = row.get_child(2)
	tc.assert_true(source.has_method("is_drag_source_hidden"), "TileView exposes drag placeholder state")
	if not source.has_method("is_drag_source_hidden"):
		_free_main(main)
		return
	var source_id = int(source.tile.id)
	var target_id = int(target.tile.id)
	var data = source._get_drag_data(Vector2.ZERO)
	tc.assert_true(data is Dictionary)
	tc.assert_eq(int(data.get("tile_id", -1)), source_id)
	tc.assert_true(source.is_drag_source_hidden(), "original tile slot is hidden while dragging")
	# Cancelled drag restores the original tile.
	source.notification(Control.NOTIFICATION_DRAG_END)
	tc.assert_false(source.is_drag_source_hidden(), "original tile returns after drag end")
	# Successful drop through the target: order changes and no slot remains hidden.
	data = source._get_drag_data(Vector2.ZERO)
	tc.assert_true(source.is_drag_source_hidden())
	target._drop_data(Vector2(1000.0, 10.0), data)
	var ids = main.ui_visible_hand_ids()
	tc.assert_eq(ids.size(), 6)
	tc.assert_eq(ids[1], target_id)
	tc.assert_eq(ids[2], source_id, "dragged tile inserted after the target")
	for child in main._hand_row.get_children():
		if child.has_method("is_drag_source_hidden"):
			tc.assert_false(child.is_drag_source_hidden(), "no hand tile remains hidden after drop")
	_free_main(main)

func _test_tile_view_interactions(tc) -> void:
	_tv_clicks = []
	_tv_drops = []
	var tv = TileViewScript.new()
	tv.tile = Tile.new(7, 2, 5)
	tv.face_down = false
	tv.clickable = true
	tc.assert_contains(tv.tooltip_text, "上 2")
	tc.assert_contains(tv.tooltip_text, "下 5")
	tv.tile = Tile.new(8, 3, 3)
	tc.assert_contains(tv.tooltip_text, "★")
	tv.size = Vector2(80, 100)
	tv.tile_clicked.connect(_on_tv_click)
	tv.tile_dropped.connect(_on_tv_drop)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	tv._gui_input(press)
	tc.assert_eq(_tv_clicks, [], "no click on press")
	tv._gui_input(release)
	tc.assert_eq(_tv_clicks, [8], "click fires on release")
	tv.clickable = false
	tv._gui_input(press)
	tv._gui_input(release)
	tc.assert_eq(_tv_clicks, [8], "non-clickable tile emits nothing")
	tv.clickable = true
	tv.draggable = false
	tc.assert_eq(tv._get_drag_data(Vector2.ZERO), null)
	tv.draggable = true
	var data = tv._get_drag_data(Vector2(10, 10))
	tc.assert_true(data is Dictionary)
	tc.assert_eq(data.get("source"), "hand")
	tc.assert_eq(data.get("tile_id"), 8)
	tc.assert_false(tv._can_drop_data(Vector2.ZERO, {"source": "hand", "tile_id": 8}))
	tc.assert_true(tv._can_drop_data(Vector2.ZERO, {"source": "hand", "tile_id": 99}))
	tc.assert_false(tv._can_drop_data(Vector2.ZERO, {"source": "other", "tile_id": 99}))
	tv._drop_data(Vector2(70, 30), {"source": "hand", "tile_id": 99})
	tv._drop_data(Vector2(10, 30), {"source": "hand", "tile_id": 98})
	tc.assert_eq(_tv_drops, [[99, 8, true], [98, 8, false]])
	tv.draggable = false
	tc.assert_false(tv._can_drop_data(Vector2.ZERO, {"source": "hand", "tile_id": 99}))
	_free_tile_view_safe(tv)

func _free_tile_view_safe(node) -> void:
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.free()

func _test_main_menu(tc) -> void:
	var main = _make_main()
	tc.assert_true(main.ui_menu_visible())
	tc.assert_false(main.ui_setup_visible())
	tc.assert_false(main.ui_game_visible())
	tc.assert_true(_tree_contains_text(main, "六華（リッカ）"), "title is shown")
	tc.assert_true(_tree_contains_text(main, "开始新游戏"), "start button exists")
	tc.assert_true(_tree_contains_text(main, "规则说明"), "rules button exists")
	main.ui_show_setup()
	tc.assert_true(main.ui_setup_visible())
	tc.assert_false(main.ui_menu_visible())
	main.ui_show_menu()
	tc.assert_true(main.ui_menu_visible())
	_free_main(main)

func _test_setup_presets(tc) -> void:
	var main = _make_main()
	main.ui_show_setup()
	main.ui_select_preset("solo_1")
	var c = main.ui_seat_configs()
	tc.assert_eq(c.size(), 2)
	tc.assert_eq(c[0].type, "human")
	tc.assert_eq(c[1].type, "ai")
	tc.assert_eq(c[1].ai_level, "normal")
	main.ui_select_preset("solo_4")
	c = main.ui_seat_configs()
	tc.assert_eq(c.size(), 5)
	tc.assert_eq(c[0].type, "human")
	for i in range(1, 5):
		tc.assert_eq(c[i].type, "ai")
		tc.assert_eq(c[i].ai_level, "normal")
	main.ui_select_preset("hotseat_3")
	c = main.ui_seat_configs()
	tc.assert_eq(c.size(), 3)
	for i in 3:
		tc.assert_eq(c[i].type, "human")
	main.ui_select_preset("hotseat_5")
	c = main.ui_seat_configs()
	tc.assert_eq(c.size(), 5)
	for i in 5:
		tc.assert_eq(c[i].type, "human")
	main.ui_select_preset("solo_2")
	c = main.ui_seat_configs()
	tc.assert_eq(c.size(), 3)
	tc.assert_eq(c[0].type, "human")
	tc.assert_eq(c[1].type, "ai")
	tc.assert_eq(c[2].type, "ai")
	tc.assert_true(_tree_contains_text(main, "开始对局"))
	_free_main(main)

func _test_setup_validation(tc) -> void:
	var main = _make_main()
	main.ui_show_setup()
	main.ui_set_seat_count(3)
	main.ui_set_seat_type(0, "ai")
	main.ui_set_seat_type(1, "ai")
	main.ui_set_seat_type(2, "ai")
	main.ui_set_seat_ai_level(0, "hard")
	main.ui_set_seat_ai_level(1, "easy")
	tc.assert_false(main.ui_start_from_setup(), "all-AI setup is rejected")
	tc.assert_contains(main.ui_setup_error(), "至少需要 1 名本地玩家")
	tc.assert_true(main.ui_setup_visible())
	main.ui_set_seat_type(2, "human")
	var c = main.ui_seat_configs()
	tc.assert_eq(c[0].name, "AI 1")
	tc.assert_eq(c[0].ai_level, "hard")
	tc.assert_eq(c[1].name, "AI 2")
	tc.assert_eq(c[1].ai_level, "easy")
	tc.assert_eq(c[2].name, "玩家1")
	tc.assert_eq(c[2].type, "human")
	tc.assert_true(main.ui_start_from_setup())
	tc.assert_true(main.ui_game_visible())
	tc.assert_false(main.ui_setup_visible())
	tc.assert_eq(main.controller.game.players_count(), 3)
	tc.assert_eq(main.controller.game.ai_level(0), "hard")
	tc.assert_eq(main.controller.game.is_human(2), true)
	_free_main(main)

# --- human actions ---

func _test_human_draw_flip_discard(tc) -> void:
	var main = _make_main()
	tc.assert_true(_start_with_human_sp0(main, ["human", "normal"]))
	tc.assert_false(main.ui_handoff_visible())
	tc.assert_eq(main.ui_visible_hand_ids().size(), 5)
	tc.assert_contains(main.ui_status_text(), "玩家1")
	main.ui_stock_clicked()
	tc.assert_eq(main.controller.game.hands[0].size(), 6)
	tc.assert_eq(main.ui_visible_hand_ids().size(), 6)
	var tile = main.controller.game.hands[0][0]
	var tile_id = tile.id
	var old_top = tile.top
	var old_bottom = tile.bottom
	main.ui_hand_tile_clicked(tile_id)
	tc.assert_eq(main.ui_selected_tile_id(), tile_id)
	main.ui_hand_tile_clicked(tile_id)
	tc.assert_eq(tile.top, old_bottom, "second click flips the tile")
	tc.assert_eq(tile.bottom, old_top)
	tc.assert_eq(main.ui_selected_tile_id(), tile_id)
	main.ui_flip_selected()
	tc.assert_eq(tile.top, old_top, "flip button flips it back")
	tc.assert_eq(tile.bottom, old_bottom)
	main.ui_discard_selected()
	tc.assert_eq(main.controller.game.turn_player, 1)
	tc.assert_eq(main.ui_selected_tile_id(), -1)
	tc.assert_eq(main.ui_visible_hand_ids().size(), 0)
	tc.assert_contains(main.ui_status_text(), "AI 1")
	var stepped = main.ui_step_ai_now()
	tc.assert_true(stepped, "AI turn can be stepped")
	if not main.controller.game.is_round_over():
		tc.assert_eq(main.controller.game.turn_player, 0)
		tc.assert_eq(main.ui_visible_hand_ids().size(), 5)
		tc.assert_true(main.controller.can_human_act())
	_free_main(main)

func _test_human_draw_face_up(tc) -> void:
	var main = _make_main()
	tc.assert_true(_start_with_human_sp0(main, ["human", "normal"]))
	main.ui_stock_clicked()
	var discarded_id = main.controller.game.hands[0][0].id
	main.ui_hand_tile_clicked(discarded_id)
	main.ui_discard_selected()
	tc.assert_eq(main.controller.game.turn_player, 1)
	main.ui_step_ai_now()
	if main.controller.game.is_round_over():
		# Deterministic seed check: if AI happened to win, just verify the discard exists
		tc.assert_eq(main.controller.game.turn_player, 1)
		_free_main(main)
		return
	tc.assert_eq(main.controller.game.turn_player, 0)
	# Discard pile contains at least the tile discarded by the human on turn 0,
	# plus the AI's discard. Click the first face-up tile.
	var discards = main.controller.game.discards
	tc.assert_true(discards.size() >= 1)
	var target_id = discards[0].id
	var hand_before = main.controller.game.hands[0].size()
	main.ui_field_tile_clicked(target_id)
	tc.assert_eq(main.controller.game.hands[0].size(), hand_before + 1)
	tc.assert_eq(main.ui_visible_hand_ids().size(), 6)
	var found = false
	for tile in main.controller.game.hands[0]:
		if tile.id == target_id:
			found = true
	tc.assert_true(found, "taken face-up tile is now in hand")
	_free_main(main)

func _test_declare_and_settlement(tc) -> void:
	var main = _make_main()
	tc.assert_true(_start_with_human_sp0(main, ["human", "normal"]))
	main.ui_stock_clicked()
	var game = main.controller.game
	game.hands[0] = _rikka_hand(600)
	game.hands[1] = _tiles([[1, 6], [2, 6], [3, 6], [4, 6], [1, 6]], 610)
	game.discards = [Tile.new(900, 6, 6)]
	main.ui_refresh()
	tc.assert_contains(main.ui_declare_button_text(), "宣言和了")
	tc.assert_contains(main.ui_declare_button_text(), "7")
	main.ui_declare_win()
	tc.assert_true(main.ui_settlement_visible())
	var text = main.ui_settlement_text()
	tc.assert_contains(text, "第 1 轮结算")
	tc.assert_contains(text, "玩家1")
	tc.assert_contains(text, "六華（リッカ）")
	tc.assert_contains(text, "基础 6 分")
	tc.assert_contains(text, "★1")
	tc.assert_contains(text, "= 7 分")
	tc.assert_contains(text, "ついでに完成")
	tc.assert_contains(text, "AI 1")
	tc.assert_contains(text, "一色（イッシキ）")
	tc.assert_contains(text, "基础 1 分")
	tc.assert_contains(text, "= 2 分")
	tc.assert_contains(text, "[6|6]★")
	tc.assert_eq(main.controller.game.scores, [7, 2])
	tc.assert_false(main.ui_handoff_visible())
	tc.assert_eq(main.ui_visible_hand_ids().size(), 0)
	main.ui_settlement_next()
	tc.assert_false(main.ui_settlement_visible())
	tc.assert_eq(main.controller.game.round_number, 2)
	tc.assert_eq(main.controller.game.turn_player, 1, "AI is the next start player")
	tc.assert_eq(main.controller.history.size(), 1)
	_free_main(main)

func _test_hotseat_handoff(tc) -> void:
	var main = _make_main()
	var configs = [
		{"name": "玩家1", "type": "human"},
		{"name": "玩家2", "type": "human"},
	]
	var started = false
	for seed_value in range(1, 400):
		if not main.ui_start_game(configs, seed_value):
			tc.assert_true(false, "could not start hot-seat game")
			break
		if main.controller.game.start_player == 0:
			started = true
			break
	tc.assert_true(started)
	tc.assert_true(main.ui_handoff_visible())
	tc.assert_contains(main.ui_handoff_text(), "请将设备交给 玩家1")
	tc.assert_eq(main.ui_visible_hand_ids().size(), 0)
	main.ui_stock_clicked()
	tc.assert_eq(main.controller.game.hands[0].size(), 5, "click blocked while handoff pending")
	main.ui_handoff_ack()
	tc.assert_false(main.ui_handoff_visible())
	tc.assert_eq(main.ui_visible_hand_ids().size(), 5)
	main.ui_stock_clicked()
	tc.assert_eq(main.controller.game.hands[0].size(), 6)
	var tile_id = main.controller.game.hands[0][0].id
	main.ui_hand_tile_clicked(tile_id)
	main.ui_discard_selected()
	tc.assert_eq(main.controller.game.turn_player, 1)
	tc.assert_true(main.ui_handoff_visible())
	tc.assert_contains(main.ui_handoff_text(), "请将设备交给 玩家2")
	tc.assert_eq(main.ui_visible_hand_ids().size(), 0)
	tc.assert_eq(main.controller.visible_hand(0).size(), 0)
	main.ui_handoff_ack()
	tc.assert_eq(main.ui_visible_hand_ids().size(), 5)
	_free_main(main)

# --- full UI-driven games ---

func _test_full_game_ui_driven(tc) -> void:
	var main = _make_main()
	tc.assert_true(_start_with_human_sp0(main, ["human", "normal"]))
	var guard = 0
	while not main.controller.game.game_over and guard < 3000:
		guard += 1
		while main.ui_step_ai_now():
			pass
		if main.controller.game.is_round_over():
			if main.ui_settlement_visible():
				tc.assert_contains(main.ui_settlement_text(), "结算")
				main.ui_settlement_next()
			continue
		if main.controller.needs_handoff():
			main.ui_handoff_ack()
		tc.assert_true(main.controller.can_human_act())
		if main.controller.game.is_awaiting_draw():
			main.ui_stock_clicked()
			if main.controller.game.is_awaiting_draw() and main.controller.game.discards.size() > 0:
				main.ui_field_tile_clicked(main.controller.game.discards[0].id)
		if main.controller.game.is_awaiting_action():
			if main.controller.game.can_declare_win():
				main.ui_declare_win()
			else:
				var ids = main.ui_visible_hand_ids()
				tc.assert_eq(ids.size(), 6)
				var id = ids[ids.size() - 1]
				main.ui_hand_tile_clicked(id)
				main.ui_discard_selected()
	tc.assert_true(main.controller.game.game_over, "UI-driven game reaches game over")
	tc.assert_true(main.controller.history.size() >= 2)
	if main.ui_settlement_visible():
		main.ui_settlement_next()
	tc.assert_true(main.ui_final_visible())
	tc.assert_contains(main.ui_final_text(), "对局结束")
	tc.assert_contains(main.ui_final_text(), "冠军")
	main.ui_final_rematch()
	tc.assert_true(main.ui_game_visible())
	tc.assert_false(main.ui_final_visible())
	tc.assert_eq(main.controller.game.round_number, 1)
	tc.assert_eq(main.controller.game.scores, [0, 0])
	main.ui_back_to_menu()
	tc.assert_true(main.ui_menu_visible())
	tc.assert_eq(main.controller, null)
	_free_main(main)

func _test_hotseat_round_ui_driven(tc) -> void:
	var main = _make_main()
	var configs = _configs(["human", "human", "human", "human", "human"])
	var started = false
	for seed_value in range(1, 400):
		if not main.ui_start_game(configs, seed_value):
			tc.assert_true(false, "could not start 5-seat hotseat game")
			break
		if main.controller.game.start_player == 0:
			started = true
			break
	tc.assert_true(started)
	var handoffs = 0
	var human_turns = 0
	var guard = 0
	while not main.controller.game.is_round_over() and guard < 1000:
		guard += 1
		if main.controller.needs_handoff():
			tc.assert_eq(main.ui_visible_hand_ids().size(), 0)
			tc.assert_true(main.ui_handoff_visible())
			main.ui_handoff_ack()
			handoffs += 1
		if not main.controller.can_human_act():
			tc.assert_true(false, "human seat should be able to act after handoff")
			break
		var p = main.controller.game.turn_player
		if main.controller.game.is_awaiting_draw():
			main.ui_stock_clicked()
			if main.controller.game.is_awaiting_draw() and main.controller.game.discards.size() > 0:
				main.ui_field_tile_clicked(main.controller.game.discards[0].id)
		if main.controller.game.is_awaiting_action():
			human_turns += 1
			if main.controller.game.can_declare_win():
				main.ui_declare_win()
			else:
				var ids = main.ui_visible_hand_ids()
				tc.assert_eq(ids.size(), 6)
				main.ui_hand_tile_clicked(ids[ids.size() - 1])
				main.ui_discard_selected()
		# After discarding, the next human must be behind the handoff overlay.
		if not main.controller.game.is_round_over() and main.controller.human_count >= 2:
			tc.assert_true(main.ui_handoff_visible(), "handoff appears before seat %d" % ((p + 1) % 5))
			tc.assert_eq(main.ui_visible_hand_ids().size(), 0)
	tc.assert_true(main.controller.game.is_round_over(), "the hot-seat round finishes")
	tc.assert_true(handoffs >= 5, "every human seat passed the device at least once")
	tc.assert_true(human_turns >= 1)
	tc.assert_true(main.ui_settlement_visible())
	tc.assert_contains(main.ui_settlement_text(), "第 1 轮结算")
	tc.assert_contains(main.ui_settlement_text(), "ついでに完成")
	main.ui_settlement_next()
	tc.assert_false(main.ui_settlement_visible())
	tc.assert_eq(main.controller.game.round_number, 2)
	tc.assert_true(main.ui_handoff_visible(), "round 2 starts behind a handoff overlay")
	_free_main(main)
