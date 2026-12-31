extends SceneTree

## Real-window UI smoke driver (also works headless for logic checks).
## Run windowed:
##   D:/six/Godot_v4.8-stable_win64_console.exe --path D:/six/script -s tests/ui_smoke.gd
## It drives the actual main scene through the same public ui_* methods wired
## to buttons, plays a 2-player game (human + AI) from round 1 through round 2
## to the final result (letting the AI timer fire naturally once), then plays
## a 5-seat hot-seat game through round 1 into round 2. Screenshots are saved
## under res://artifacts/ui_smoke/ when a renderer is available.

var main = null
var failed := false
var _shot_dir := ""

func _initialize() -> void:
	_shot_dir = ProjectSettings.globalize_path("res://artifacts/ui_smoke")
	var err = DirAccess.make_dir_recursive_absolute(_shot_dir)
	if err != OK and err != ERR_ALREADY_EXISTS:
		print("SMOKE NOTE: could not create screenshot dir: ", err)
	_run()

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("SMOKE PASS: ", msg)
	else:
		failed = true
		print("SMOKE FAIL: ", msg)

func _two_frames() -> void:
	await process_frame
	await process_frame

func _snap(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img = root.get_texture().get_image()
	if img == null:
		print("SMOKE NOTE: viewport image unavailable for ", name)
		return
	var path = _shot_dir + "/" + name + ".png"
	var err = img.save_png(path)
	if err != OK:
		print("SMOKE NOTE: failed to save ", path, " err=", err)
	else:
		print("SMOKE SHOT: ", path)

func _new_main() -> void:
	if main != null:
		if main.get_parent() != null:
			main.get_parent().remove_child(main)
		main.queue_free()
		main = null
		await process_frame
	var scene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _two_frames()

func _run() -> void:
	await _new_main()
	_check(main.ui_menu_visible(), "menu is the first screen")
	_check(_find_label_text("开始新游戏"), "main menu shows 开始新游戏")
	await _snap("01_menu")

	# Rules overlay on the main menu
	main.ui_show_rules()
	await _two_frames()
	await _snap("01b_rules_overlay")
	main.ui_hide_rules()
	await process_frame

	# ---- scenario 1: 2 players, 1 human + 1 AI ----
	main.ui_show_setup()
	main.ui_select_preset("solo_1")
	await _two_frames()
	await _snap("02_setup_1v1")
	var configs_2p = main.ui_seat_configs()
	_check(configs_2p.size() == 2 and configs_2p[0].type == "human" and configs_2p[1].type == "ai", "setup preset 1 human + 1 AI")
	var started := false
	for s in range(1, 800):
		if not main.ui_start_game(configs_2p, s):
			continue
		if main.controller.game.start_player == 0:
			started = true
			break
	_check(started, "2-player game started with the human as start player")
	await _two_frames()
	_check(main.ui_visible_hand_ids().size() == 5, "2-player: human sees 5 starting hand tiles")
	await _snap("03_table_2p_start")

	var guard := 0
	var settled_snapped := false
	var round2_snapped := false
	var face_up_taken := false
	var timer_exercised := false
	var arrange_exercised := false
	var timer_fired_ok := false
	while guard < 16000:
		guard += 1
		var c = main.controller
		var g = c.game
		if g.is_round_over():
			if main.ui_settlement_visible():
				if not settled_snapped:
					settled_snapped = true
					await _snap("04_settlement_2p")
				main.ui_settlement_next()
				await _two_frames()
			if g.game_over:
				if main.ui_final_visible():
					await _snap("05b_final_result")
				break
			continue
		if g.round_number >= 2 and not round2_snapped:
			round2_snapped = true
			await _snap("05_table_2p_round2")
		if not g.is_human(g.turn_player):
			if not timer_exercised:
				# Let the real AI timer fire naturally (no manual stepping).
				timer_exercised = true
				var turn_before: int = g.turn_player
				var start_ms := Time.get_ticks_msec()
				while not g.is_round_over() and g.turn_player == turn_before and Time.get_ticks_msec() - start_ms < 8000:
					await process_frame
				timer_fired_ok = g.is_round_over() or g.turn_player != turn_before
				_check(timer_fired_ok, "2-player: AI took its turn automatically via the UI timer")
				await _two_frames()
			else:
				main.ui_step_ai_now()
				await _two_frames()
			continue
		if c.needs_handoff():
			main.ui_handoff_ack()
			await process_frame
			continue
		if c.can_human_act():
			if g.is_awaiting_draw():
				if not face_up_taken and g.discards.size() > 0:
					face_up_taken = true
					main.ui_field_tile_clicked(g.discards[0].id)
				else:
					main.ui_stock_clicked()
					if g.is_awaiting_draw() and g.discards.size() > 0:
						main.ui_field_tile_clicked(g.discards[0].id)
				await _two_frames()
			if g.is_awaiting_action():
				if not arrange_exercised:
					arrange_exercised = true
					var arr_ids = main.ui_visible_hand_ids()
					if arr_ids.size() == 6:
						main.ui_hand_tile_clicked(arr_ids[0])
						main.ui_move_selected_right()
						main.ui_move_selected_left()
						main.ui_sort_hand()
						var sorted_ids = main.ui_visible_hand_ids()
						if sorted_ids.size() == 6:
							main.ui_hand_tile_dropped(sorted_ids[5], sorted_ids[1], false)
						_check(main.ui_selected_tile_id() >= 0, "2-player: select / move / sort / drag-drop arranged the hand")
						await _two_frames()
				if g.can_declare_win():
					main.ui_declare_win()
				else:
					var ids = main.ui_visible_hand_ids()
					if ids.size() > 0:
						var first = ids[0]
						main.ui_hand_tile_clicked(first)
						main.ui_hand_tile_clicked(first)   # second click flips
						main.ui_flip_selected()            # flip back via button
						var last = ids[ids.size() - 1]
						main.ui_hand_tile_clicked(last)
						main.ui_discard_selected()
				await _two_frames()
			continue
		await process_frame
	var game_2p = main.controller.game
	_check(game_2p.game_over, "2-player: game reached game over")
	_check(game_2p.round_number >= 2, "2-player: round 1 finished and round 2 was played (round=%d)" % game_2p.round_number)
	_check(round2_snapped, "2-player: round 2 table was shown")
	_check(settled_snapped, "2-player: settlement panel was shown with details")
	_check(main.ui_final_visible(), "2-player: final result panel is visible")
	_check(main.ui_final_text().find("冠军") >= 0, "2-player: final result names the champion")
	_check(timer_fired_ok, "2-player: AI timer fired without manual stepping")
	_check(face_up_taken, "2-player: taking a face-up field tile was exercised")
	_check(arrange_exercised, "2-player: hand arrangement controls were exercised")

	# ---- scenario 2: 5 humans hot-seat ----
	await _new_main()
	main.ui_show_setup()
	main.ui_select_preset("hotseat_5")
	await _two_frames()
	await _snap("06_setup_hotseat5")
	var configs_5p = main.ui_seat_configs()
	var all_human: bool = configs_5p.size() == 5
	for cfg in configs_5p:
		if cfg.type != "human":
			all_human = false
	_check(all_human, "setup preset 5 humans hot-seat")
	started = false
	for s in range(1, 800):
		if not main.ui_start_game(configs_5p, s):
			continue
		if main.controller.game.start_player == 0:
			started = true
			break
	_check(started, "5-seat hot-seat game started with seat 1 first")
	await _two_frames()
	_check(main.ui_handoff_visible(), "5-seat hot-seat: handoff overlay shown at start")
	_check(main.ui_visible_hand_ids().size() == 0, "5-seat hot-seat: hand hidden behind handoff overlay")
	_check(main.ui_handoff_text().find("请将设备交给 玩家1") >= 0, "5-seat hot-seat: handoff names 玩家1")
	await _snap("07_hotseat_handoff")
	main.ui_handoff_ack()
	await _two_frames()
	_check(main.ui_visible_hand_ids().size() == 5, "5-seat hot-seat: hand visible after acknowledgement")
	await _snap("08_hotseat_table")

	guard = 0
	var handoffs := 0
	var hotseat_settled_snapped := false
	var privacy_ok := true
	while guard < 30000:
		guard += 1
		var c2 = main.controller
		var g2 = c2.game
		if g2.is_round_over():
			if main.ui_settlement_visible():
				if not hotseat_settled_snapped:
					hotseat_settled_snapped = true
					await _snap("09_hotseat_settlement")
			break
		if c2.needs_handoff():
			if main.ui_visible_hand_ids().size() != 0 or not main.ui_handoff_visible():
				privacy_ok = false
			handoffs += 1
			main.ui_handoff_ack()
			await process_frame
			continue
		if c2.can_human_act():
			if g2.is_awaiting_draw():
				main.ui_stock_clicked()
				if g2.is_awaiting_draw() and g2.discards.size() > 0:
					main.ui_field_tile_clicked(g2.discards[0].id)
				await process_frame
			if g2.is_awaiting_action():
				if g2.can_declare_win():
					main.ui_declare_win()
				else:
					var ids5 = main.ui_visible_hand_ids()
					if ids5.size() > 0:
						main.ui_hand_tile_clicked(ids5[ids5.size() - 1])
						main.ui_discard_selected()
				await process_frame
			continue
		await process_frame
	var game_5p = main.controller.game
	_check(game_5p.is_round_over(), "5-seat hot-seat: round 1 finished")
	_check(main.ui_settlement_visible(), "5-seat hot-seat: settlement panel visible")
	_check(hotseat_settled_snapped, "5-seat hot-seat: settlement screenshot taken")
	_check(handoffs >= 2, "5-seat hot-seat: multiple handoffs occurred (%d)" % handoffs)
	_check(privacy_ok, "5-seat hot-seat: hand stayed hidden at every handoff")
	_check(main.ui_settlement_text().find("ついでに完成") >= 0, "5-seat hot-seat: settlement includes ついでに完成 section")
	main.ui_settlement_next()
	await _two_frames()
	_check(main.controller.game.round_number == 2 and not main.controller.game.game_over, "5-seat hot-seat: advanced to round 2")
	_check(main.ui_handoff_visible(), "5-seat hot-seat: round 2 waits behind handoff overlay")
	await _snap("10_hotseat_round2_handoff")

	# cleanup
	if main.get_parent() != null:
		main.get_parent().remove_child(main)
	main.queue_free()
	await process_frame
	if failed:
		print("SMOKE RESULT: FAILED")
		quit(1)
	else:
		print("SMOKE RESULT: OK")
		quit(0)

func _find_label_text(needle: String) -> bool:
	var stack = [main]
	while stack.size() > 0:
		var node = stack.pop_back()
		if node is Label and needle in node.text:
			return true
		if node is Button and needle in node.text:
			return true
		for child in node.get_children():
			stack.append(child)
	return false
