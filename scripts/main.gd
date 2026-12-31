extends Control

## 六華（リッカ） — main scene controller for the simplified Chinese 2D UI.
## Builds menu, setup, table, settlement and overlay screens in code and wires
## them to the node-free GameController. Public ui_* methods are shared by the
## buttons and the headless UI tests.

const Controller = preload("res://scripts/game_controller.gd")
const Rules = preload("res://scripts/rules.gd")
const TileScript = preload("res://scripts/tile.gd")
const TileViewScript = preload("res://scripts/ui/tile_view.gd")

const COLOR_BG := Color("#0d2f25")
const COLOR_PANEL := Color("#12382c")
const COLOR_PANEL_LIGHT := Color("#184538")
const COLOR_PANEL_BORDER := Color("#3f6b56")
const COLOR_TEXT := Color("#f2ead7")
const COLOR_TEXT_DIM := Color("#b9c7bb")
const COLOR_GOLD := Color("#f6c453")
const COLOR_GOLD_SOFT := Color("#f0d089")
const COLOR_ERROR := Color("#ff9d9d")
const COLOR_ACCENT_ROW := Color("#245444")
const LOG_ACTOR_COLORS := [
	Color("#f6c453"), Color("#7fd6ff"), Color("#ff9ecb"), Color("#9ee493"), Color("#c9b1ff"),
]

const PRESET_BUTTON_LABELS := [
	"1 人 + 1 AI", "1 人 + 2 AI", "1 人 + 3 AI", "1 人 + 4 AI",
	"2 人热坐", "3 人热坐", "4 人热坐", "5 人热坐",
]
const AI_LEVELS := ["easy", "normal", "hard"]
const AI_LEVEL_LABELS := ["简单", "普通", "困难"]
const AI_LEVEL_DISPLAY := {"easy": "简单", "normal": "普通", "hard": "困难"}

const RULES_PARAGRAPHS := [
	["游戏目标", "用 6 张手牌凑成「役」，比对手更早宣言和了并赢取分数。某位玩家达到 10 分及以上，或所有玩家都担任过 2 次庄家（スタP）后游戏结束；总分最高者获胜，同分并列冠军。"],
	["牌与★", "42 枚牌：1～6 的 21 种无序对子各 2 枚。每枚牌上下各有一个数字，可以上下翻转（180°）。上下数字相同的 6 种牌是 ★ 牌（共 12 枚）。"],
	["回合流程", "每人起始 5 张手牌（仅自己可见）。轮到你时：① 摸牌——点击中央牌堆抽 1 张暗牌，或点击场上的明牌取走 1 张，手牌变为 6 张；② 可点击手牌选中，再次点击（或按「翻转所选牌」）翻转该牌；③ 若 6 张牌能组成役，可按「宣言和了」结束本轮，也可以不宣言、直接弃牌；④ 选择 1 张手牌弃到场上（明牌），轮到下一位（顺时针）。"],
	["基础役种", "一色（イッシキ）：6 张牌的一侧数字全部相同 —— 1 分。\n三連（サンレン）：6 张牌分成两组 3 张；每组同侧数字相同，另一侧为 3 个连续数字（1-2-3、2-3-4、3-4-5、4-5-6；6 与 1 不相连）—— 3 分。\n六華（リッカ）：6 张牌一侧数字全部相同，另一侧恰好是 1～6 —— 6 分。\n若同时成立多个役，取最高役计分。"],
	["★ 辉光奖励", "和了时，6 张牌中每有 1 张 ★ 牌（上下同数），额外 +1 分。六華必定包含 1 张 ★ 牌，因此实际为 7 分。"],
	["ついでに完成（顺便完成）", "和了者计分后，其余每位玩家检查自己的 5 张手牌：只要能借用场上任意 1 张明牌（不真的取走）凑成任意役，即可获得相同役分 + 该牌包含的 ★ 奖励。同一张明牌可以被多人借用；每人只计一次，取可成立最高分。"],
	["轮次与结束", "有人和了即本轮结束。结算后由下一位（顺时针）担任庄家（スタP）开始新一轮：重洗全部牌，每人重新发 5 张，分数保留。某位玩家达到 10 分及以上，或所有玩家都担任过 2 次庄家后游戏结束。"],
	["本作操作", "点击牌堆或场上明牌摸牌；点击手牌选中，再点一次翻转上下数字；拖动牌、使用「◀ 左移 / 右移 ▶」或键盘 ← → 可调整手牌顺序，「整理手牌」会按当前下侧、上侧数字自动排序（摸牌前后都可以整理）。「弃掉所选牌」「翻转所选牌（F）」「宣言和了（Enter）」也可用键盘操作，Esc 取消选中。手牌下方会实时显示当前能否和了与得分。热坐（多人共用设备）时，每到下一位本地玩家回合会出现交接遮罩，点击「查看手牌」后才显示手牌；AI 手牌始终隐藏。追加规则卡（三対/三色/輝光/無双/立直/ロン）不包含在本作中。"],
]

# --- controller / flow state ---
var controller = null
var current_screen := "menu"
var selected_tile_id := -1
var ai_delay_sec := 0.45

var _final_shown := false
var _last_seat_configs: Array = []
var _ai_timer: Timer
var _displayed_hand_ids: Array = []

# --- setup state ---
var _setup_count := 2
var _setup_seat_types: Array = ["human", "ai"]
var _setup_seat_levels: Array = ["normal", "normal"]
var _selected_preset_id := "solo_1"
var _preset_buttons: Dictionary = {}
var _setup_count_opt: OptionButton
var _setup_seats_box: VBoxContainer
var _setup_error_label: Label
var _setup_type_opts: Array = []
var _setup_level_opts: Array = []
var _setup_hint_labels: Array = []

# --- screens ---
var menu_screen: Control
var setup_screen: Control
var game_screen: Control
var rules_overlay: Control
var handoff_overlay: Control
var settlement_overlay: Control
var final_overlay: Control

# --- game screen nodes ---
var _round_label: Label
var _sp_label: Label
var _status_label: Label
var _stock_view
var _stock_count_label: Label
var _field_title: Label
var _field_grid: GridContainer
var _hand_title: Label
var _hand_row: HBoxContainer
var _eval_label: Label
var _left_btn: Button
var _right_btn: Button
var _flip_btn: Button
var _sort_btn: Button
var _discard_btn: Button
var _declare_btn: Button
var _clear_btn: Button
var _scores_box: VBoxContainer
var _log_scroll: ScrollContainer
var _log_box: VBoxContainer
var _rendered_log_blocks: Array = []

# --- overlay nodes ---
var _handoff_title: Label
var _handoff_sub: Label
var _settlement_title: Label
var _settlement_content: VBoxContainer
var _settlement_next_btn: Button
var _settlement_text_cache := ""
var _final_title: Label
var _final_content: VBoxContainer
var _final_text_cache := ""

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _init() -> void:
	theme = _build_theme()
	_build_ui()
	_set_visible_screens("menu")

func _on_quit_pressed() -> void:
	get_tree().quit()

func _build_theme() -> Theme:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"Microsoft YaHei", "Microsoft YaHei UI", "SimHei", "Noto Sans CJK SC",
		"PingFang SC", "WenQuanYi Micro Hei", "Arial Unicode MS", "sans-serif",
	])
	var th := Theme.new()
	th.default_font = font
	th.default_font_size = 16
	th.set_color("font_color", "Label", COLOR_TEXT)
	th.set_color("font_color", "Button", COLOR_TEXT)
	th.set_color("font_hover_color", "Button", Color("#fff6dd"))
	th.set_color("font_pressed_color", "Button", COLOR_GOLD)
	th.set_color("font_focus_color", "Button", COLOR_TEXT)
	th.set_color("font_disabled_color", "Button", Color("#7f9186"))
	th.set_color("font_color", "OptionButton", COLOR_TEXT)
	th.set_color("font_hover_color", "OptionButton", Color("#fff6dd"))
	th.set_color("font_pressed_color", "OptionButton", COLOR_GOLD)
	th.set_color("font_focus_color", "OptionButton", COLOR_TEXT)
	th.set_color("font_disabled_color", "OptionButton", Color("#7f9186"))
	var normal := _sb(Color("#244f3f"), Color("#4f7c67"), 1, 8)
	var hover := _sb(Color("#2f6250"), Color("#7fae95"), 1, 8)
	var pressed := _sb(Color("#1b3f32"), Color("#f0c96b"), 1, 8)
	var disabled := _sb(Color("#19352b"), Color("#2c4d40"), 1, 8)
	var focus := _sb(Color(0, 0, 0, 0), Color("#f0c96b"), 2, 8)
	for type_name in ["Button", "OptionButton"]:
		th.set_stylebox("normal", type_name, normal)
		th.set_stylebox("hover", type_name, hover)
		th.set_stylebox("pressed", type_name, pressed)
		th.set_stylebox("disabled", type_name, disabled)
		th.set_stylebox("focus", type_name, focus)
	th.set_stylebox("panel", "PanelContainer", _sb(COLOR_PANEL, COLOR_PANEL_BORDER, 1, 12))
	return th

func _sb(bg: Color, border: Color, border_w: int = 1, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _panel_style(panel: PanelContainer, bg: Color, border: Color, radius: int = 12, border_w: int = 1) -> void:
	var sb := _sb(bg, border, border_w, radius)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", sb)

func _style_primary(button: Button) -> void:
	var normal := _sb(Color("#e3ad3c"), Color("#f8dd8b"), 2, 10)
	var hover := _sb(Color("#f2be50"), Color("#fff0b8"), 2, 10)
	var pressed := _sb(Color("#c8922b"), Color("#f8dd8b"), 2, 10)
	var focus := _sb(Color(0, 0, 0, 0), Color("#fff0b8"), 2, 10)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_color_override("font_color", Color("#2a1c05"))
	button.add_theme_color_override("font_hover_color", Color("#2a1c05"))
	button.add_theme_color_override("font_pressed_color", Color("#2a1c05"))
	button.add_theme_color_override("font_focus_color", Color("#2a1c05"))
	button.add_theme_color_override("font_disabled_color", Color("#6d603f"))

func _label(text: String, font_size: int = 16, color: Color = COLOR_TEXT, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _button(text: String, min_width: float = 0, min_height: float = 44, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(min_width, min_height)
	if primary:
		_style_primary(button)
	return button

func _spacer(height: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer

func _clear_box(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

func _full_rect(child: Control) -> void:
	child.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

# ---------------------------------------------------------------------------
# Build UI
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_full_rect(bg)
	_build_menu_screen()
	_build_setup_screen()
	_build_game_screen()
	_build_handoff_overlay()
	_build_settlement_overlay()
	_build_final_overlay()
	_build_rules_overlay()
	_ai_timer = Timer.new()
	_ai_timer.one_shot = true
	_ai_timer.wait_time = ai_delay_sec
	_ai_timer.timeout.connect(_on_ai_timer_timeout)
	add_child(_ai_timer)

func _build_menu_screen() -> void:
	menu_screen = Control.new()
	add_child(menu_screen)
	_full_rect(menu_screen)
	var center := CenterContainer.new()
	menu_screen.add_child(center)
	_full_rect(center)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)
	var title := _label("六華（リッカ）", 76, COLOR_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(title)
	var sub := _label("用 6 张牌凑成役，抢先打上夜空的花火", 20, COLOR_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(sub)
	box.add_child(_spacer(26))
	var start_btn := _button("开始新游戏", 360, 58, true)
	start_btn.add_theme_font_size_override("font_size", 22)
	start_btn.pressed.connect(ui_show_setup)
	box.add_child(start_btn)
	var rules_btn := _button("规则说明", 360, 50)
	rules_btn.add_theme_font_size_override("font_size", 18)
	rules_btn.pressed.connect(ui_show_rules)
	box.add_child(rules_btn)
	var quit_btn := _button("退出游戏", 360, 50)
	quit_btn.add_theme_font_size_override("font_size", 18)
	quit_btn.pressed.connect(_on_quit_pressed)
	box.add_child(quit_btn)
	box.add_child(_spacer(24))
	var foot := _label("基础规则版 · 2～5 人 · 支持热坐与 AI 对手（简单 / 普通 / 困难）", 14, COLOR_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(foot)

func _build_setup_screen() -> void:
	setup_screen = Control.new()
	add_child(setup_screen)
	_full_rect(setup_screen)
	var center := CenterContainer.new()
	setup_screen.add_child(center)
	_full_rect(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(900, 690)
	_panel_style(panel, COLOR_PANEL, COLOR_PANEL_BORDER)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(_label("新游戏配置", 34, COLOR_GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	box.add_child(_label("选择总人数与每个座位的控制方式；至少需要 1 名本地玩家。", 15, COLOR_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	box.add_child(_label("快速预设", 16, COLOR_GOLD_SOFT, HORIZONTAL_ALIGNMENT_LEFT))
	var preset_flow := HFlowContainer.new()
	preset_flow.add_theme_constant_override("h_separation", 8)
	preset_flow.add_theme_constant_override("v_separation", 8)
	box.add_child(preset_flow)
	_preset_buttons = {}
	for i in PRESET_BUTTON_LABELS.size():
		var preset_id := _preset_id_for_index(i)
		var btn := _button(PRESET_BUTTON_LABELS[i], 0, 38)
		btn.add_theme_font_size_override("font_size", 14)
		btn.toggle_mode = true
		btn.tooltip_text = "一键套用「%s」的座位配置" % PRESET_BUTTON_LABELS[i]
		btn.pressed.connect(ui_select_preset.bind(preset_id))
		preset_flow.add_child(btn)
		_preset_buttons[preset_id] = btn
	var count_row := HBoxContainer.new()
	count_row.add_theme_constant_override("separation", 10)
	box.add_child(count_row)
	var count_lbl := _label("总人数", 16, COLOR_TEXT)
	count_lbl.custom_minimum_size = Vector2(90, 0)
	count_row.add_child(count_lbl)
	_setup_count_opt = OptionButton.new()
	_setup_count_opt.custom_minimum_size = Vector2(140, 38)
	for n in range(2, 6):
		_setup_count_opt.add_item("%d 人" % n, n)
	_setup_count_opt.select(0)
	_setup_count_opt.item_selected.connect(_on_setup_count_selected)
	count_row.add_child(_setup_count_opt)
	count_row.add_child(_label("（AI 可在 2～5 人局中占 0～4 席）", 13, COLOR_TEXT_DIM))
	box.add_child(_label("座位设置", 16, COLOR_GOLD_SOFT, HORIZONTAL_ALIGNMENT_LEFT))
	_setup_seats_box = VBoxContainer.new()
	_setup_seats_box.add_theme_constant_override("separation", 8)
	box.add_child(_setup_seats_box)
	_setup_error_label = _label("", 15, COLOR_ERROR, HORIZONTAL_ALIGNMENT_LEFT)
	box.add_child(_setup_error_label)
	var buttons_row := HBoxContainer.new()
	buttons_row.add_theme_constant_override("separation", 10)
	box.add_child(buttons_row)
	var back_btn := _button("返回主菜单", 180, 46)
	back_btn.pressed.connect(ui_back_to_menu)
	buttons_row.add_child(back_btn)
	var grow := Control.new()
	grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons_row.add_child(grow)
	var start_btn := _button("开始对局", 230, 50, true)
	start_btn.add_theme_font_size_override("font_size", 20)
	start_btn.pressed.connect(_on_start_pressed)
	buttons_row.add_child(start_btn)
	_rebuild_setup_rows()
	_set_selected_preset("solo_1")

func _preset_id_for_index(i: int) -> String:
	if i < 4:
		return "solo_%d" % (i + 1)
	return "hotseat_%d" % (i - 2)

func _preset_seats(preset_id: String) -> Array:
	if preset_id.begins_with("solo_"):
		var ai_count := int(preset_id.split("_")[1])
		var seats := ["human"]
		for i in ai_count:
			seats.append("ai")
		return seats
	if preset_id.begins_with("hotseat_"):
		var count := int(preset_id.split("_")[1])
		var seats2 := []
		for i in count:
			seats2.append("human")
		return seats2
	return []

func _rebuild_setup_rows() -> void:
	_clear_box(_setup_seats_box)
	_setup_type_opts = []
	_setup_level_opts = []
	_setup_hint_labels = []
	for i in _setup_count:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var seat_lbl := _label("座位 %d" % (i + 1), 16, COLOR_TEXT)
		seat_lbl.custom_minimum_size = Vector2(84, 0)
		row.add_child(seat_lbl)
		var type_opt := OptionButton.new()
		type_opt.add_item("本地玩家", 0)
		type_opt.add_item("AI", 1)
		type_opt.custom_minimum_size = Vector2(150, 38)
		type_opt.select(0 if _setup_seat_types[i] == "human" else 1)
		type_opt.item_selected.connect(_on_setup_type_selected.bind(i))
		row.add_child(type_opt)
		var level_opt := OptionButton.new()
		for idx in AI_LEVELS.size():
			level_opt.add_item(AI_LEVEL_LABELS[idx], idx)
		level_opt.custom_minimum_size = Vector2(130, 38)
		level_opt.select(max(0, AI_LEVELS.find(str(_setup_seat_levels[i]))))
		level_opt.disabled = _setup_seat_types[i] == "human"
		level_opt.item_selected.connect(_on_setup_level_selected.bind(i))
		row.add_child(level_opt)
		var hint := _label("", 13, COLOR_TEXT_DIM)
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(hint)
		_setup_seats_box.add_child(row)
		_setup_type_opts.append(type_opt)
		_setup_level_opts.append(level_opt)
		_setup_hint_labels.append(hint)
		_refresh_setup_row_hint(i)

func _refresh_setup_row_hint(i: int) -> void:
	if i < 0 or i >= _setup_hint_labels.size():
		return
	if _setup_seat_types[i] == "human":
		_setup_hint_labels[i].text = "本地玩家 · 热坐（共用设备，回合间显示交接遮罩）"
	else:
		_setup_hint_labels[i].text = "AI 对手 · 难度：" + str(AI_LEVEL_DISPLAY.get(_setup_seat_levels[i], "普通"))

func _on_setup_count_selected(index: int) -> void:
	ui_set_seat_count(index + 2)

func _on_setup_type_selected(index: int, seat: int) -> void:
	_setup_seat_types[seat] = "ai" if index == 1 else "human"
	if seat < _setup_level_opts.size():
		_setup_level_opts[seat].disabled = _setup_seat_types[seat] == "human"
	_refresh_setup_row_hint(seat)
	_clear_preset_selection()
	_setup_error_label.text = ""

func _on_setup_level_selected(index: int, seat: int) -> void:
	_setup_seat_levels[seat] = AI_LEVELS[clampi(index, 0, AI_LEVELS.size() - 1)]
	_refresh_setup_row_hint(seat)
	_clear_preset_selection()

func _on_start_pressed() -> void:
	ui_start_from_setup()

func _build_game_screen() -> void:
	game_screen = Control.new()
	add_child(game_screen)
	_full_rect(game_screen)
	var margin := MarginContainer.new()
	game_screen.add_child(margin)
	_full_rect(margin)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 10)
	margin.add_child(root_box)

	# Top bar
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 14)
	root_box.add_child(top_bar)
	_round_label = _label("第 1 轮", 22, COLOR_GOLD)
	top_bar.add_child(_round_label)
	_sp_label = _label("庄家（スタP）：-", 16, COLOR_TEXT_DIM)
	_sp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(_sp_label)
	var rules_btn := _button("规则说明", 0, 38)
	rules_btn.add_theme_font_size_override("font_size", 14)
	rules_btn.pressed.connect(ui_show_rules)
	top_bar.add_child(rules_btn)
	var menu_btn := _button("返回主菜单", 0, 38)
	menu_btn.add_theme_font_size_override("font_size", 14)
	menu_btn.pressed.connect(ui_back_to_menu)
	top_bar.add_child(menu_btn)

	# Body
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_box.add_child(body)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(left)

	_status_label = _label("", 18, COLOR_GOLD_SOFT)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(0, 28)
	left.add_child(_status_label)

	# Center panel: stock + face-up field
	var center_panel := PanelContainer.new()
	_panel_style(center_panel, COLOR_PANEL, COLOR_PANEL_BORDER)
	center_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(center_panel)
	var center_box := HBoxContainer.new()
	center_box.add_theme_constant_override("separation", 16)
	center_panel.add_child(center_box)

	var stock_box := VBoxContainer.new()
	stock_box.alignment = BoxContainer.ALIGNMENT_CENTER
	stock_box.add_theme_constant_override("separation", 8)
	stock_box.custom_minimum_size = Vector2(110, 0)
	center_box.add_child(stock_box)
	stock_box.add_child(_label("牌堆（暗牌）", 15, COLOR_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	_stock_view = TileViewScript.new()
	_stock_view.face_down = true
	_stock_view.custom_minimum_size = Vector2(76, 108)
	_stock_view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stock_view.tile_clicked.connect(_on_stock_view_clicked)
	stock_box.add_child(_stock_view)
	_stock_count_label = _label("剩余 0 张", 14, COLOR_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	stock_box.add_child(_stock_count_label)

	var field_box := VBoxContainer.new()
	field_box.add_theme_constant_override("separation", 6)
	field_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_box.add_child(field_box)
	_field_title = _label("场上明牌（弃牌区）", 15, COLOR_TEXT_DIM)
	field_box.add_child(_field_title)
	var field_scroll := ScrollContainer.new()
	field_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	field_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	field_box.add_child(field_scroll)
	_field_grid = GridContainer.new()
	_field_grid.columns = 8
	_field_grid.add_theme_constant_override("h_separation", 6)
	_field_grid.add_theme_constant_override("v_separation", 6)
	_field_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field_scroll.add_child(_field_grid)

	# Hand panel
	var hand_panel := PanelContainer.new()
	_panel_style(hand_panel, COLOR_PANEL, COLOR_PANEL_BORDER)
	left.add_child(hand_panel)
	var hand_box := VBoxContainer.new()
	hand_box.add_theme_constant_override("separation", 6)
	hand_panel.add_child(hand_box)
	_hand_title = _label("你的手牌", 15, COLOR_TEXT_DIM)
	hand_box.add_child(_hand_title)
	var hand_center := CenterContainer.new()
	hand_center.custom_minimum_size = Vector2(0, 124)
	hand_box.add_child(hand_center)
	_hand_row = HBoxContainer.new()
	_hand_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_row.add_theme_constant_override("separation", 10)
	hand_center.add_child(_hand_row)
	_eval_label = _label("", 14, COLOR_GOLD_SOFT, HORIZONTAL_ALIGNMENT_CENTER)
	_eval_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hand_box.add_child(_eval_label)
	var move_row := HBoxContainer.new()
	move_row.alignment = BoxContainer.ALIGNMENT_CENTER
	move_row.add_theme_constant_override("separation", 8)
	hand_box.add_child(move_row)
	_left_btn = _button("◀ 左移", 88, 40)
	_left_btn.tooltip_text = "将选中的手牌向左移动一格（键盘 ←）"
	_left_btn.pressed.connect(ui_move_selected_left)
	move_row.add_child(_left_btn)
	_right_btn = _button("右移 ▶", 88, 40)
	_right_btn.tooltip_text = "将选中的手牌向右移动一格（键盘 →）"
	_right_btn.pressed.connect(ui_move_selected_right)
	move_row.add_child(_right_btn)
	_flip_btn = _button("翻转所选牌", 118, 40)
	_flip_btn.tooltip_text = "上下翻转选中的牌（键盘 F；也可再次点击已选中的牌）"
	_flip_btn.pressed.connect(ui_flip_selected)
	move_row.add_child(_flip_btn)
	_sort_btn = _button("整理手牌", 104, 40)
	_sort_btn.tooltip_text = "按当前下侧数字、上侧数字自动整理手牌顺序；也可以直接拖动牌调整顺序"
	_sort_btn.pressed.connect(ui_sort_hand)
	move_row.add_child(_sort_btn)
	_clear_btn = _button("取消选择", 100, 40)
	_clear_btn.tooltip_text = "取消选中（键盘 Esc）"
	_clear_btn.pressed.connect(ui_clear_selection)
	move_row.add_child(_clear_btn)
	var action_row := HBoxContainer.new()
	action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	action_row.add_theme_constant_override("separation", 12)
	hand_box.add_child(action_row)
	_discard_btn = _button("弃掉所选牌", 160, 42)
	_discard_btn.tooltip_text = "把选中的手牌弃到场上（明牌），然后轮到下一位"
	_discard_btn.pressed.connect(ui_discard_selected)
	action_row.add_child(_discard_btn)
	_declare_btn = _button("宣言和了", 200, 42, true)
	_declare_btn.tooltip_text = "6 张手牌组成役时宣言和了（键盘 Enter）；也可以不宣言、直接弃牌"
	_declare_btn.pressed.connect(ui_declare_win)
	action_row.add_child(_declare_btn)

	# Right column: scoreboard + log
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 10)
	right.custom_minimum_size = Vector2(346, 0)
	body.add_child(right)
	var score_panel := PanelContainer.new()
	_panel_style(score_panel, COLOR_PANEL, COLOR_PANEL_BORDER)
	right.add_child(score_panel)
	var score_v := VBoxContainer.new()
	score_v.add_theme_constant_override("separation", 6)
	score_panel.add_child(score_v)
	score_v.add_child(_label("计分板", 17, COLOR_GOLD_SOFT))
	_scores_box = VBoxContainer.new()
	_scores_box.add_theme_constant_override("separation", 4)
	score_v.add_child(_scores_box)
	var log_panel := PanelContainer.new()
	_panel_style(log_panel, COLOR_PANEL, COLOR_PANEL_BORDER)
	log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(log_panel)
	var log_v := VBoxContainer.new()
	log_v.add_theme_constant_override("separation", 6)
	log_panel.add_child(log_v)
	log_v.add_child(_label("行动日志", 18, COLOR_GOLD_SOFT))
	_log_scroll = ScrollContainer.new()
	_log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	log_v.add_child(_log_scroll)
	_log_box = VBoxContainer.new()
	_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_box.add_theme_constant_override("separation", 8)
	_log_scroll.add_child(_log_box)

func _make_overlay_root() -> Control:
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false
	add_child(overlay)
	_full_rect(overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.06, 0.05, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)
	_full_rect(dim)
	return overlay

func _build_handoff_overlay() -> void:
	handoff_overlay = _make_overlay_root()
	var center := CenterContainer.new()
	handoff_overlay.add_child(center)
	_full_rect(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(600, 0)
	_panel_style(panel, Color("#143a2e"), COLOR_GOLD, 14, 2)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	_handoff_title = _label("请将设备交给 玩家", 32, COLOR_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_handoff_title)
	_handoff_sub = _label("确认其他玩家看不到屏幕后，点击下方按钮查看手牌。", 17, COLOR_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_handoff_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_handoff_sub)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	var ack_btn := _button("查看手牌", 240, 52, true)
	ack_btn.add_theme_font_size_override("font_size", 20)
	ack_btn.pressed.connect(ui_handoff_ack)
	btn_row.add_child(ack_btn)

func _build_settlement_overlay() -> void:
	settlement_overlay = _make_overlay_root()
	var center := CenterContainer.new()
	settlement_overlay.add_child(center)
	_full_rect(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(840, 0)
	_panel_style(panel, Color("#12352a"), COLOR_GOLD, 14, 2)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	_settlement_title = _label("第 1 轮结算", 30, COLOR_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_settlement_title)
	_settlement_content = VBoxContainer.new()
	_settlement_content.add_theme_constant_override("separation", 7)
	box.add_child(_settlement_content)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	_settlement_next_btn = _button("下一轮", 240, 48, true)
	_settlement_next_btn.add_theme_font_size_override("font_size", 19)
	_settlement_next_btn.pressed.connect(ui_settlement_next)
	btn_row.add_child(_settlement_next_btn)

func _build_final_overlay() -> void:
	final_overlay = _make_overlay_root()
	var center := CenterContainer.new()
	final_overlay.add_child(center)
	_full_rect(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 0)
	_panel_style(panel, Color("#12352a"), COLOR_GOLD, 14, 2)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	_final_title = _label("对局结束", 36, COLOR_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_final_title)
	_final_content = VBoxContainer.new()
	_final_content.add_theme_constant_override("separation", 8)
	box.add_child(_final_content)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	box.add_child(btn_row)
	var rematch_btn := _button("再来一局", 200, 48, true)
	rematch_btn.add_theme_font_size_override("font_size", 18)
	rematch_btn.pressed.connect(ui_final_rematch)
	btn_row.add_child(rematch_btn)
	var menu_btn := _button("返回主菜单", 200, 48)
	menu_btn.add_theme_font_size_override("font_size", 18)
	menu_btn.pressed.connect(ui_back_to_menu)
	btn_row.add_child(menu_btn)

func _build_rules_overlay() -> void:
	rules_overlay = _make_overlay_root()
	var center := CenterContainer.new()
	rules_overlay.add_child(center)
	_full_rect(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(940, 700)
	_panel_style(panel, Color("#12352a"), COLOR_PANEL_BORDER, 14)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(_label("规则说明", 30, COLOR_GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.add_theme_constant_override("separation", 8)
	scroll.add_child(text_box)
	for para in RULES_PARAGRAPHS:
		text_box.add_child(_label(para[0], 18, COLOR_GOLD_SOFT))
		var body := _label(para[1], 15, COLOR_TEXT)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text_box.add_child(body)
		text_box.add_child(_spacer(2))
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	var close_btn := _button("关闭", 220, 46, true)
	close_btn.pressed.connect(ui_hide_rules)
	btn_row.add_child(close_btn)

# ---------------------------------------------------------------------------
# Screens and setup API
# ---------------------------------------------------------------------------

func _set_visible_screens(screen: String) -> void:
	current_screen = screen
	menu_screen.visible = screen == "menu"
	setup_screen.visible = screen == "setup"
	game_screen.visible = screen == "game"

func ui_show_menu() -> void:
	_set_visible_screens("menu")

func ui_show_rules() -> void:
	if rules_overlay != null:
		rules_overlay.visible = true

func ui_hide_rules() -> void:
	if rules_overlay != null:
		rules_overlay.visible = false

func ui_clear_selection() -> void:
	selected_tile_id = -1
	if controller != null:
		_refresh_game()

func ui_show_setup() -> void:
	_set_visible_screens("setup")
	_setup_error_label.text = ""
	_setup_count_opt.select(_setup_count - 2)
	_rebuild_setup_rows()

func ui_set_seat_count(n: int) -> void:
	var count := clampi(n, 2, 5)
	_clear_preset_selection()
	while _setup_seat_types.size() < count:
		_setup_seat_types.append("ai")
		_setup_seat_levels.append("normal")
	if _setup_seat_types.size() > count:
		_setup_seat_types.resize(count)
		_setup_seat_levels.resize(count)
	_setup_count = count
	if _setup_count_opt != null:
		_setup_count_opt.select(count - 2)
	_setup_error_label.text = ""
	_rebuild_setup_rows()

func ui_set_seat_type(index: int, kind: String) -> void:
	if index < 0 or index >= _setup_count:
		return
	if kind != "human" and kind != "ai":
		return
	_setup_seat_types[index] = kind
	if index < _setup_type_opts.size():
		_setup_type_opts[index].select(0 if kind == "human" else 1)
	if index < _setup_level_opts.size():
		_setup_level_opts[index].disabled = kind == "human"
	_refresh_setup_row_hint(index)
	_clear_preset_selection()
	_setup_error_label.text = ""

func ui_set_seat_ai_level(index: int, level: String) -> void:
	if index < 0 or index >= _setup_count:
		return
	if not AI_LEVELS.has(level):
		return
	_setup_seat_levels[index] = level
	if index < _setup_level_opts.size():
		_setup_level_opts[index].select(AI_LEVELS.find(level))
	_refresh_setup_row_hint(index)
	_clear_preset_selection()

func ui_select_preset(preset_id: String) -> void:
	var seats := _preset_seats(preset_id)
	if seats.is_empty():
		return
	_setup_count = seats.size()
	_setup_seat_types = seats.duplicate()
	_setup_seat_levels = []
	for i in seats.size():
		_setup_seat_levels.append("normal")
	if _setup_count_opt != null:
		_setup_count_opt.select(seats.size() - 2)
	_setup_error_label.text = ""
	_rebuild_setup_rows()
	_set_selected_preset(preset_id)

func _set_selected_preset(preset_id: String) -> void:
	_selected_preset_id = preset_id
	for id in _preset_buttons:
		var btn = _preset_buttons[id]
		if is_instance_valid(btn):
			btn.button_pressed = (str(id) == preset_id)

func _clear_preset_selection() -> void:
	if _selected_preset_id != "":
		_set_selected_preset("")

func ui_selected_preset() -> String:
	return _selected_preset_id

## Builds normalized seat configs from the setup screen state.
func ui_seat_configs() -> Array:
	var out := []
	var human_n := 0
	var ai_n := 0
	for i in _setup_count:
		if _setup_seat_types[i] == "human":
			human_n += 1
			out.append({"name": "玩家%d" % human_n, "type": "human"})
		else:
			ai_n += 1
			out.append({
				"name": "AI %d" % ai_n,
				"type": "ai",
				"ai_level": str(_setup_seat_levels[i]),
			})
	return out

func ui_setup_error() -> String:
	return _setup_error_label.text if _setup_error_label != null else ""

func ui_start_from_setup() -> bool:
	var configs := ui_seat_configs()
	var humans := 0
	for cfg in configs:
		if cfg.type == "human":
			humans += 1
	if humans < 1:
		_setup_error_label.text = "至少需要 1 名本地玩家（人类）；请把至少 1 个座位设为本地玩家。"
		return false
	_setup_error_label.text = ""
	return ui_start_game(configs, -1)

# ---------------------------------------------------------------------------
# Game lifecycle API
# ---------------------------------------------------------------------------

func ui_start_game(configs: Array, seed_value: int = -1) -> bool:
	var next_controller = Controller.new(configs, seed_value)
	if not next_controller.game.valid:
		return false
	_stop_ai_timer()
	controller = next_controller
	_last_seat_configs = configs.duplicate(true)
	selected_tile_id = -1
	_final_shown = false
	_displayed_hand_ids = []
	if rules_overlay != null:
		rules_overlay.visible = false
	_set_visible_screens("game")
	_refresh_game()
	return true

func ui_back_to_menu() -> void:
	_stop_ai_timer()
	controller = null
	selected_tile_id = -1
	_final_shown = false
	_displayed_hand_ids = []
	if handoff_overlay != null:
		handoff_overlay.visible = false
	if settlement_overlay != null:
		settlement_overlay.visible = false
	if final_overlay != null:
		final_overlay.visible = false
	if rules_overlay != null:
		rules_overlay.visible = false
	_set_visible_screens("menu")

func ui_final_rematch() -> void:
	if _last_seat_configs.is_empty():
		return
	ui_start_game(_last_seat_configs.duplicate(true), -1)

func ui_refresh() -> void:
	if controller != null:
		_refresh_game()

func ui_settlement_next() -> void:
	if controller == null:
		return
	var game = controller.game
	if not game.is_round_over():
		return
	if game.game_over:
		_final_shown = true
		_refresh_game()
		return
	if controller.next_round():
		selected_tile_id = -1
		_final_shown = false
		_refresh_game()

# ---------------------------------------------------------------------------
# Human actions API
# ---------------------------------------------------------------------------

func ui_stock_clicked() -> void:
	if controller == null:
		return
	if not controller.can_human_act() or not controller.game.is_awaiting_draw():
		return
	if controller.game.stock.is_empty():
		return
	controller.human_draw_from_stock()
	selected_tile_id = -1
	_refresh_game()

func ui_field_tile_clicked(tile_id: int) -> void:
	if controller == null:
		return
	if not controller.can_human_act() or not controller.game.is_awaiting_draw():
		return
	controller.human_draw_from_discard(tile_id)
	selected_tile_id = -1
	_refresh_game()

func ui_hand_tile_clicked(tile_id: int) -> void:
	if controller == null:
		return
	if not controller.can_human_act():
		return
	var hand: Array = controller.visible_hand(controller.game.turn_player)
	if not _hand_has_id(hand, tile_id):
		return
	if selected_tile_id == tile_id:
		controller.human_flip(tile_id)
	else:
		selected_tile_id = tile_id
	_refresh_game()

func ui_flip_selected() -> void:
	if controller == null:
		return
	if not controller.can_human_act():
		return
	if selected_tile_id < 0:
		return
	if controller.human_flip(selected_tile_id):
		_refresh_game()

func ui_move_selected_left() -> void:
	_move_selected(-1)

func ui_move_selected_right() -> void:
	_move_selected(1)

func _move_selected(delta: int) -> void:
	if controller == null:
		return
	if not controller.can_human_act() or selected_tile_id < 0:
		return
	if controller.human_move_tile_by(selected_tile_id, delta):
		_refresh_game()

func ui_sort_hand() -> void:
	if controller == null:
		return
	if not controller.can_human_act():
		return
	if controller.human_sort_hand():
		_refresh_game()

## Moves a hand tile to a final 0-based index; keeps that tile selected.
func ui_move_hand_tile(tile_id: int, to_index: int) -> bool:
	if controller == null:
		return false
	if not controller.can_human_act():
		return false
	if controller.human_move_tile(tile_id, to_index):
		selected_tile_id = tile_id
		_refresh_game()
		return true
	return false

## Drag & drop handler from a hand tile: insert the dragged tile before or
## after the target tile depending on which half received the drop.
func ui_hand_tile_dropped(dragged_id: int, target_id: int, drop_right: bool) -> void:
	if controller == null:
		return
	if not controller.can_human_act():
		return
	if dragged_id == target_id:
		return
	var hand: Array = controller.game.hands[controller.game.turn_player]
	var from := _index_in_hand(hand, dragged_id)
	var target := _index_in_hand(hand, target_id)
	if from < 0 or target < 0:
		return
	var new_index := target + (1 if drop_right else 0)
	if from < new_index:
		new_index -= 1
	if controller.human_move_tile(dragged_id, new_index):
		selected_tile_id = dragged_id
		_refresh_game()

func ui_discard_selected() -> void:
	if controller == null:
		return
	var game = controller.game
	if not controller.can_human_act() or not game.is_awaiting_action():
		return
	if selected_tile_id < 0:
		return
	if controller.human_discard(selected_tile_id):
		selected_tile_id = -1
		_refresh_game()

func ui_declare_win() -> void:
	if controller == null:
		return
	var game = controller.game
	if not controller.can_human_act() or not game.is_awaiting_action():
		return
	if not game.can_declare_win():
		return
	if controller.human_declare_win():
		selected_tile_id = -1
		_refresh_game()

func ui_handoff_ack() -> void:
	if controller == null:
		return
	if controller.acknowledge_handoff():
		_refresh_game()

# ---------------------------------------------------------------------------
# Keyboard shortcuts
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if rules_overlay != null and rules_overlay.visible:
		if key.keycode == KEY_ESCAPE:
			ui_hide_rules()
			_mark_input_handled()
		return
	if current_screen != "game" or controller == null:
		return
	match key.keycode:
		KEY_LEFT:
			ui_move_selected_left()
			_mark_input_handled()
		KEY_RIGHT:
			ui_move_selected_right()
			_mark_input_handled()
		KEY_F:
			ui_flip_selected()
			_mark_input_handled()
		KEY_ESCAPE:
			ui_clear_selection()
			_mark_input_handled()
		KEY_ENTER, KEY_KP_ENTER:
			if controller.can_human_act() and controller.game.is_awaiting_action() and controller.game.can_declare_win():
				ui_declare_win()
				_mark_input_handled()

func _mark_input_handled() -> void:
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()

# ---------------------------------------------------------------------------
# AI stepping
# ---------------------------------------------------------------------------

func _on_stock_view_clicked(_tile_id: int = -1) -> void:
	ui_stock_clicked()

func _stop_ai_timer() -> void:
	if _ai_timer != null:
		_ai_timer.stop()

func _on_ai_timer_timeout() -> void:
	ui_step_ai_now()

## Executes the pending AI turn immediately (also used by the UI timer and
## headless smoke drivers). Returns false when it is not an AI turn.
func ui_step_ai_now() -> bool:
	if controller == null:
		return false
	var game = controller.game
	if not game.valid or game.is_round_over() or game.game_over:
		return false
	if game.is_human(game.turn_player):
		return false
	_stop_ai_timer()
	controller.step_ai_turn()
	selected_tile_id = -1
	_refresh_game()
	return true

func _maybe_schedule_ai() -> void:
	if controller == null:
		return
	var game = controller.game
	if not game.valid or game.is_round_over() or game.game_over:
		return
	if game.is_human(game.turn_player):
		return
	if _ai_timer != null and _ai_timer.is_inside_tree() and _ai_timer.is_stopped():
		_ai_timer.start(ai_delay_sec)

# ---------------------------------------------------------------------------
# Refresh
# ---------------------------------------------------------------------------

func _refresh_game() -> void:
	if controller == null or not controller.game.valid:
		return
	var game = controller.game
	var round_over: bool = game.is_round_over()
	var show_final: bool = _final_shown and game.game_over
	var show_settlement: bool = round_over and not show_final
	if show_settlement:
		_build_settlement()
	if show_final:
		_build_final()
	settlement_overlay.visible = show_settlement
	final_overlay.visible = show_final
	handoff_overlay.visible = (not round_over) and controller.needs_handoff()
	if handoff_overlay.visible:
		_handoff_title.text = "请将设备交给 %s" % controller.handoff_name()
	_round_label.text = "第 %d 轮" % game.round_number
	_sp_label.text = "庄家（スタP）：%s" % controller.seat_name(game.start_player)
	_status_label.text = _status_text()
	_rebuild_scoreboard()
	_refresh_stock()
	_refresh_field()
	_refresh_hand()
	_refresh_actions()
	_refresh_log()
	if not round_over and not show_final:
		_maybe_schedule_ai()

func _status_text() -> String:
	if controller == null:
		return ""
	var game = controller.game
	if game.is_round_over():
		return "本轮结束 — 请在结算面板确认得分" if not game.game_over else "对局结束 — 请在结算面板确认最终结果"
	if controller.needs_handoff():
		return "等待交接设备：请把设备交给 %s" % controller.handoff_name()
	var p: int = game.turn_player
	var name: String = controller.seat_name(p)
	if not game.is_human(p):
		return "%s 正在思考…" % name
	if game.is_awaiting_draw():
		if game.stock.is_empty():
			return "轮到 %s：牌堆已空，请点击场上的明牌取走 1 张（可先整理手牌）" % name
		if game.discards.is_empty():
			return "轮到 %s：点击「牌堆」摸 1 张暗牌（可先点击/拖动整理手牌）" % name
		return "轮到 %s：点击「牌堆」摸 1 张暗牌，或点击场上的明牌取走它（可先点击/拖动整理手牌）" % name
	var ev: Dictionary = game.evaluate_current()
	if ev.yaku != Rules.YAKU_NONE:
		return "轮到 %s：可以宣言和了（%s，%d 分），也可以不宣言直接弃牌；可拖动或按 ← → 调整顺序" % [
			name, ev.display_name, ev.total_points,
		]
	if selected_tile_id >= 0:
		return "轮到 %s：已选中一张牌 — 可翻转（F）、左移/右移（← →）或弃掉" % name
	return "轮到 %s：点击手牌选中；再次点击翻转；拖动或按 ← → 调整顺序；选好后弃牌" % name

func _rebuild_scoreboard() -> void:
	_clear_box(_scores_box)
	if controller == null:
		return
	var game = controller.game
	for i in range(game.players_count()):
		var row_panel := PanelContainer.new()
		var active: bool = (i == game.turn_player) and not game.is_round_over()
		if active:
			_panel_style(row_panel, COLOR_ACCENT_ROW, Color("#e8c36c"), 8, 1)
		else:
			_panel_style(row_panel, Color("#173f32"), Color("#2c5545"), 8, 1)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row_panel.add_child(row)
		_scores_box.add_child(row_panel)
		var marker := _label("▶" if active else " ", 14, COLOR_GOLD)
		marker.custom_minimum_size = Vector2(18, 0)
		row.add_child(marker)
		var name_lbl := _label(controller.seat_name(i), 15, COLOR_TEXT)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_lbl)
		if i == game.start_player:
			row.add_child(_label("庄", 15, COLOR_GOLD))
		var type_text := "本地玩家" if game.is_human(i) else "AI·" + str(AI_LEVEL_DISPLAY.get(game.ai_level(i), "普通"))
		row.add_child(_label(type_text, 12, COLOR_TEXT_DIM))
		var score_lbl := _label("%d 分" % int(game.scores[i]), 17, COLOR_GOLD_SOFT)
		row.add_child(score_lbl)
		row.add_child(_label("庄×%d" % int(game.sp_counts[i]), 12, COLOR_TEXT_DIM))

func _refresh_stock() -> void:
	var game = controller.game
	var awaiting_draw: bool = controller.can_human_act() and game.is_awaiting_draw()
	_stock_view.tile = null
	_stock_view.face_down = true
	_stock_view.selected = false
	_stock_view.clickable = awaiting_draw and not game.stock.is_empty()
	_stock_count_label.text = "剩余 %d 张" % game.stock.size()
	_field_title.text = "场上明牌（点击即可取走）" if awaiting_draw and not game.discards.is_empty() else "场上明牌（弃牌区）"

func _refresh_field() -> void:
	_clear_box(_field_grid)
	var game = controller.game
	var awaiting_draw: bool = controller.can_human_act() and game.is_awaiting_draw()
	if game.discards.is_empty():
		var empty_lbl := _label("（场上暂无明牌）", 14, COLOR_TEXT_DIM)
		_field_grid.add_child(empty_lbl)
		return
	for tile in game.discards:
		var view = _make_tile_view(tile, false, false, awaiting_draw, Vector2(48, 68), ui_field_tile_clicked)
		_field_grid.add_child(view)

func _refresh_hand() -> void:
	_clear_box(_hand_row)
	_displayed_hand_ids = []
	var game = controller.game
	var can_act: bool = controller.can_human_act()
	var p: int = game.turn_player
	if can_act:
		var hand: Array = controller.visible_hand(p)
		if selected_tile_id >= 0 and not _hand_has_id(hand, selected_tile_id):
			selected_tile_id = -1
		if hand.is_empty():
			_hand_row.add_child(_label("（手牌已隐藏）", 15, COLOR_TEXT_DIM))
		else:
			for tile in hand:
				_displayed_hand_ids.append(int(tile.id))
				var view = _make_tile_view(
					tile, false, int(tile.id) == selected_tile_id, true,
					Vector2(72, 100), ui_hand_tile_clicked
				)
				view.draggable = true
				view.tile_dropped.connect(ui_hand_tile_dropped)
				_hand_row.add_child(view)
		if game.is_awaiting_draw():
			_hand_title.text = "你的手牌（%d 张）— 可拖动调整顺序、点击选中并翻转；请先摸牌" % hand.size()
		else:
			_hand_title.text = "你的手牌（%d 张）— 拖动调整顺序；点击选中，再点一次翻转" % hand.size()
	else:
		if controller.needs_handoff():
			_hand_row.add_child(_label("（请先交接设备，再查看手牌）", 15, COLOR_TEXT_DIM))
			_hand_title.text = "手牌已隐藏"
		elif game.is_round_over():
			_hand_row.add_child(_label("（本轮已结束）", 15, COLOR_TEXT_DIM))
			_hand_title.text = "手牌"
		elif game.is_human(p):
			_hand_row.add_child(_label("（等待该玩家的回合）", 15, COLOR_TEXT_DIM))
			_hand_title.text = "手牌已隐藏"
		else:
			_hand_row.add_child(_label("（AI 手牌已隐藏）", 15, COLOR_TEXT_DIM))
			_hand_title.text = "AI 手牌（隐藏）"
	_refresh_eval_label()

func _refresh_eval_label() -> void:
	if _eval_label == null:
		return
	_eval_label.text = ""
	if controller == null or not controller.can_human_act():
		return
	var game = controller.game
	if game.is_awaiting_draw():
		_eval_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
		_eval_label.text = "手牌 5 张 — 摸牌（暗牌或场上明牌）后显示役评估"
		return
	var ev: Dictionary = game.evaluate_current()
	if ev.yaku != Rules.YAKU_NONE:
		_eval_label.add_theme_color_override("font_color", COLOR_GOLD)
		_eval_label.text = "当前可和了：%s ｜ 基础 %d 分 + ★%d = %d 分（也可以不宣言继续弃牌）" % [
			ev.display_name, ev.base_points, ev.star_count, ev.total_points,
		]
	else:
		_eval_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
		_eval_label.text = "当前 6 张尚未组成役 — 选择一张弃掉"

func _refresh_actions() -> void:
	var game = controller.game
	var can_act: bool = controller.can_human_act()
	var can_decide: bool = can_act and game.is_awaiting_action()
	var hand: Array = []
	if can_act:
		hand = controller.visible_hand(game.turn_player)
	var selected_valid: bool = selected_tile_id >= 0 and _hand_has_id(hand, selected_tile_id)
	var sel_index := _index_in_hand(hand, selected_tile_id) if selected_valid else -1
	_flip_btn.disabled = not (can_act and selected_valid)
	_left_btn.disabled = not (can_act and selected_valid and sel_index > 0)
	_right_btn.disabled = not (can_act and selected_valid and sel_index >= 0 and sel_index < hand.size() - 1)
	_sort_btn.disabled = not (can_act and hand.size() >= 2)
	_clear_btn.disabled = selected_tile_id < 0
	_discard_btn.disabled = not (can_decide and selected_valid)
	var can_win: bool = can_decide and game.can_declare_win()
	_declare_btn.disabled = not can_win
	if can_win:
		var ev: Dictionary = game.evaluate_current()
		_declare_btn.text = "宣言和了（%d 分）" % ev.total_points
	else:
		_declare_btn.text = "宣言和了"

# Returns the player index whose name prefixes this log line, or -1 for
# system lines (round start, round scores, game over).
func _log_actor_for_line(line: String) -> int:
	if controller == null:
		return -1
	var best := -1
	var best_len := -1
	for i in range(controller.game.players_count()):
		var seat_name: String = controller.seat_name(i)
		if line.begins_with(seat_name + " ") and seat_name.length() > best_len:
			best = i
			best_len = seat_name.length()
	return best

func _seat_log_color(seat: int) -> Color:
	return LOG_ACTOR_COLORS[posmod(seat, LOG_ACTOR_COLORS.size())]

func _refresh_log() -> void:
	_clear_box(_log_box)
	_rendered_log_blocks = []
	if controller == null:
		return
	var lines: Array = controller.log
	var start: int = maxi(0, lines.size() - 300)
	for i in range(start, lines.size()):
		var line := str(lines[i])
		var actor := _log_actor_for_line(line)
		if _rendered_log_blocks.is_empty() or int(_rendered_log_blocks[-1]["actor"]) != actor:
			_rendered_log_blocks.append({"actor": actor, "lines": []})
		_rendered_log_blocks[-1]["lines"].append(line)
	for block in _rendered_log_blocks:
		var actor := int(block["actor"])
		if actor < 0:
			for line in block["lines"]:
				var sys_lbl := _label(str(line), 13, COLOR_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
				sys_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				sys_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				_log_box.add_child(sys_lbl)
			continue
		var color := _seat_log_color(actor)
		var panel := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(color.r, color.g, color.b, 0.10)
		sb.border_color = color
		sb.border_width_left = 3
		sb.corner_radius_top_left = 6
		sb.corner_radius_bottom_left = 6
		sb.corner_radius_top_right = 4
		sb.corner_radius_bottom_right = 4
		sb.content_margin_left = 9
		sb.content_margin_right = 8
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		panel.add_theme_stylebox_override("panel", sb)
		var inner := VBoxContainer.new()
		inner.add_theme_constant_override("separation", 2)
		panel.add_child(inner)
		var name_text: String = controller.seat_name(actor)
		inner.add_child(_label(name_text, 14, color))
		for line in block["lines"]:
			var message := str(line)
			if message.begins_with(name_text + " "):
				message = message.substr(name_text.length() + 1)
			var msg_color := COLOR_TEXT
			if message.begins_with("和了！") or message.begins_with("ついでに完成"):
				msg_color = COLOR_GOLD_SOFT
			var lbl := _label(message, 14, msg_color)
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			inner.add_child(lbl)
		_log_box.add_child(panel)
	call_deferred("_scroll_log_to_bottom")

## Grouped blocks currently rendered in the action log (for tests / smoke).
func ui_log_blocks() -> Array:
	return _rendered_log_blocks.duplicate(true)

func ui_log_text() -> String:
	var parts := []
	for block in _rendered_log_blocks:
		parts.append_array(block["lines"])
	return "\n".join(parts)

func _scroll_log_to_bottom() -> void:
	if _log_scroll == null:
		return
	var bar = _log_scroll.get_v_scroll_bar()
	if bar != null:
		_log_scroll.scroll_vertical = int(bar.max_value)

# ---------------------------------------------------------------------------
# Tile view helpers
# ---------------------------------------------------------------------------

func _make_tile_view(tile, face_down: bool, selected: bool, clickable: bool, tile_size: Vector2, handler: Callable = Callable()):
	var view = TileViewScript.new()
	view.tile = tile
	view.face_down = face_down
	view.selected = selected
	view.clickable = clickable
	view.custom_minimum_size = tile_size
	view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if handler.is_valid():
		view.tile_clicked.connect(handler)
	return view

func _tile_text(tile) -> String:
	if tile == null:
		return "[?]"
	var s = "[%d|%d]" % [int(tile.top), int(tile.bottom)]
	if tile.is_star():
		s += "★"
	return s

func _hand_has_id(hand: Array, tile_id: int) -> bool:
	return _index_in_hand(hand, tile_id) >= 0

func _index_in_hand(hand: Array, tile_id: int) -> int:
	if tile_id < 0:
		return -1
	for i in range(hand.size()):
		if int(hand[i].id) == tile_id:
			return i
	return -1

# ---------------------------------------------------------------------------
# Settlement / final overlays
# ---------------------------------------------------------------------------

func _add_rich_line(box: VBoxContainer, text: String, font_size: int, color: Color, lines: Array, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var lbl := _label(text, font_size, color, align)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(lbl)
	lines.append(text)

func _build_settlement() -> void:
	if controller == null:
		return
	var game = controller.game
	var res: Dictionary = game.round_result
	if res.is_empty():
		return
	_clear_box(_settlement_content)
	var lines := []
	_settlement_title.text = "第 %d 轮结算" % int(res.round)
	lines.append(_settlement_title.text)
	var wr: Dictionary = res.winner_result
	var winner_name: String = controller.seat_name(res.winner)
	_add_rich_line(_settlement_content,
		"和了者：%s ｜ 役种：%s ｜ 基础 %d 分 + ★%d = %d 分" % [
			winner_name, wr.display_name, int(wr.base_points), int(wr.star_count), int(wr.total_points),
		], 18, COLOR_GOLD_SOFT, lines, HORIZONTAL_ALIGNMENT_CENTER)
	# Winner's hand tiles
	var winner_row := HBoxContainer.new()
	winner_row.alignment = BoxContainer.ALIGNMENT_CENTER
	winner_row.add_theme_constant_override("separation", 6)
	_settlement_content.add_child(winner_row)
	for tdict in res.winner_tiles:
		var t = TileScript.new(int(tdict.id), int(tdict.top), int(tdict.bottom))
		var tv = _make_tile_view(t, false, false, false, Vector2(52, 76))
		winner_row.add_child(tv)
	# Incidental completion
	_add_rich_line(_settlement_content, "ついでに完成（顺便完成）", 17, COLOR_GOLD_SOFT, lines)
	if res.incidental.is_empty():
		_add_rich_line(_settlement_content, "无 — 其他玩家无法借用场上明牌完成役", 15, COLOR_TEXT_DIM, lines)
	else:
		for entry in res.incidental:
			var r: Dictionary = entry.result
			var borrowed = _find_tile_in_discards(int(r.used_tile_id))
			var tile_desc := _tile_text(borrowed)
			var line := "%s：%s ｜ 基础 %d 分 + ★%d = %d 分（借用场上 %s）" % [
				controller.seat_name(entry.player), r.display_name,
				int(r.base_points), int(r.star_count), int(r.total_points), tile_desc,
			]
			_add_rich_line(_settlement_content, line, 15, COLOR_TEXT, lines)
	# Gains and totals
	var gained_parts := []
	var total_parts := []
	for i in range(game.players_count()):
		gained_parts.append("%s +%d" % [controller.seat_name(i), int(res.gained[i])])
		total_parts.append("%s %d 分" % [controller.seat_name(i), int(game.scores[i])])
	_add_rich_line(_settlement_content, "本轮得分：%s" % "，".join(gained_parts), 15, COLOR_TEXT, lines)
	_add_rich_line(_settlement_content, "当前总分：%s" % "，".join(total_parts), 15, COLOR_TEXT, lines)
	if game.game_over:
		_add_rich_line(_settlement_content, "终局条件已达成 — 点击下方按钮查看最终结果。", 15, COLOR_GOLD, lines)
		_settlement_next_btn.text = "查看最终结果"
	else:
		_settlement_next_btn.text = "下一轮"
	_settlement_text_cache = "\n".join(lines)

func _find_tile_in_discards(tile_id: int):
	if controller == null:
		return null
	for tile in controller.game.discards:
		if int(tile.id) == tile_id:
			return tile
	return null

func _build_final() -> void:
	if controller == null:
		return
	var game = controller.game
	_clear_box(_final_content)
	var lines := []
	_final_title.text = "对局结束"
	lines.append("对局结束")
	var champion_names := []
	for c in game.champions:
		champion_names.append(controller.seat_name(c))
	if champion_names.size() > 1:
		_add_rich_line(_final_content, "并列冠军：%s" % "、".join(champion_names), 26, COLOR_GOLD, lines, HORIZONTAL_ALIGNMENT_CENTER)
	elif champion_names.size() == 1:
		_add_rich_line(_final_content, "冠军：%s" % champion_names[0], 28, COLOR_GOLD, lines, HORIZONTAL_ALIGNMENT_CENTER)
	_final_content.add_child(_spacer(6))
	for i in range(game.players_count()):
		var mark := "★ " if game.champions.has(i) else "   "
		var type_text := "本地玩家" if game.is_human(i) else "AI·" + str(AI_LEVEL_DISPLAY.get(game.ai_level(i), "普通"))
		var line := "%s%s（%s）：%d 分 ｜ 担任庄家 %d 次" % [
			mark, controller.seat_name(i), type_text, int(game.scores[i]), int(game.sp_counts[i]),
		]
		_add_rich_line(_final_content, line, 18, COLOR_TEXT if game.champions.has(i) else COLOR_TEXT_DIM, lines, HORIZONTAL_ALIGNMENT_CENTER)
	_final_content.add_child(_spacer(4))
	_add_rich_line(_final_content, "结束条件：有人达到 10 分，或全员各担任 2 次庄家（スタP）", 14, COLOR_TEXT_DIM, lines, HORIZONTAL_ALIGNMENT_CENTER)
	_final_text_cache = "\n".join(lines)

# ---------------------------------------------------------------------------
# Read-only getters (used by tests / smoke drivers)
# ---------------------------------------------------------------------------

func ui_menu_visible() -> bool:
	return current_screen == "menu"
func ui_setup_visible() -> bool:
	return current_screen == "setup"
func ui_game_visible() -> bool:
	return current_screen == "game"
func ui_handoff_visible() -> bool:
	return handoff_overlay != null and handoff_overlay.visible
func ui_handoff_text() -> String:
	if _handoff_title == null:
		return ""
	return _handoff_title.text + "\n" + _handoff_sub.text
func ui_settlement_visible() -> bool:
	return settlement_overlay != null and settlement_overlay.visible
func ui_settlement_text() -> String:
	return _settlement_text_cache
func ui_final_visible() -> bool:
	return final_overlay != null and final_overlay.visible
func ui_final_text() -> String:
	return _final_text_cache
func ui_visible_hand_ids() -> Array:
	return _displayed_hand_ids.duplicate()
func ui_selected_tile_id() -> int:
	return selected_tile_id
func ui_status_text() -> String:
	return _status_label.text if _status_label != null else ""
func ui_declare_button_text() -> String:
	return _declare_btn.text if _declare_btn != null else ""
func ui_eval_label_text() -> String:
	return _eval_label.text if _eval_label != null else ""

## action: left / right / flip / sort / clear / discard / declare
func ui_action_enabled(action: String) -> bool:
	match action:
		"left":
			return _left_btn != null and not _left_btn.disabled
		"right":
			return _right_btn != null and not _right_btn.disabled
		"flip":
			return _flip_btn != null and not _flip_btn.disabled
		"sort":
			return _sort_btn != null and not _sort_btn.disabled
		"clear":
			return _clear_btn != null and not _clear_btn.disabled
		"discard":
			return _discard_btn != null and not _discard_btn.disabled
		"declare":
			return _declare_btn != null and not _declare_btn.disabled
	return false
