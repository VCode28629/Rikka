extends Control

## A self-drawn Rikka tile widget (2D). Shows a domino-like tile with a number
## on the top half and a number on the bottom half. Tiles whose numbers match
## show a gold star (★). Also used face-down for the stock, and as a static
## display widget for the settlement panel.

signal tile_clicked(tile_id: int)
signal tile_dropped(dragged_id: int, target_id: int, drop_right: bool)

const FACE_COLOR := Color("#fbf4e3")
const FACE_BORDER := Color("#7b5a31")
const SELECTED_BORDER := Color("#ffd257")
const TOP_COLOR := Color("#9e2f2f")
const BOTTOM_COLOR := Color("#1f3b6b")
const STAR_COLOR := Color("#c98a12")
const BACK_COLOR := Color("#1d3c60")
const BACK_BORDER := Color("#d6b25e")
const BACK_INNER := Color("#2f5a86")

var tile = null:
	set(value):
		tile = value
		_refresh_tooltip()
		queue_redraw()

var face_down := false:
	set(value):
		face_down = value
		_refresh_tooltip()
		queue_redraw()

var selected := false:
	set(value):
		selected = value
		queue_redraw()

var clickable := false:
	set(value):
		clickable = value
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if value else Control.CURSOR_ARROW
		queue_redraw()

var draggable := false:
	set(value):
		draggable = value
		_refresh_tooltip()

var _hovered := false
var _pressed := false
var _drag_hidden := false

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	tooltip_text = ""
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

func _on_mouse_entered() -> void:
	_hovered = true
	queue_redraw()

func _on_mouse_exited() -> void:
	_hovered = false
	_pressed = false
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_pressed = false
	elif what == NOTIFICATION_DRAG_END:
		if _drag_hidden:
			_drag_hidden = false
			queue_redraw()

## True while this tile is the source of an active drag (the original slot is
## drawn as an empty placeholder instead of a second tile).
func is_drag_source_hidden() -> bool:
	return _drag_hidden

func _refresh_tooltip() -> void:
	if face_down or tile == null:
		tooltip_text = "暗牌（牌背）" if face_down else ""
		return
	var text := "上 %d · 下 %d" % [int(tile.top), int(tile.bottom)]
	if tile.is_star():
		text += " · ★ 辉光牌（上下同数）"
	if draggable:
		text += "\n拖动可调整顺序 · 单击选中 · 再次点击翻转"
	tooltip_text = text

func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if mb.pressed:
		if _drag_hidden:
			# Safety fallback in case a drag end notification was missed.
			_drag_hidden = false
			queue_redraw()
		if clickable:
			_pressed = true
	else:
		var was_pressed := _pressed
		_pressed = false
		if was_pressed and clickable:
			var id := -1
			if tile != null:
				id = int(tile.id)
			tile_clicked.emit(id)

## Starts a hand-tile drag. Returns null unless the tile is draggable and clickable.
func _get_drag_data(_at_position: Vector2):
	if not draggable or not clickable or tile == null:
		return null
	_pressed = false
	_drag_hidden = true
	queue_redraw()
	var preview = get_script().new()
	preview.tile = tile
	preview.face_down = false
	preview.clickable = false
	preview.draggable = false
	preview.custom_minimum_size = custom_minimum_size
	preview.size = custom_minimum_size
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.modulate = Color(1.0, 1.0, 1.0, 0.9)
	if is_inside_tree():
		set_drag_preview(preview)
	return {"source": "hand", "tile_id": int(tile.id)}

func _can_drop_data(_at_position: Vector2, data) -> bool:
	if not (data is Dictionary):
		return false
	if data.get("source", "") != "hand":
		return false
	if not draggable or tile == null:
		return false
	var dragged_id := int(data.get("tile_id", -1))
	return dragged_id >= 0 and dragged_id != int(tile.id)

func _drop_data(at_position: Vector2, data) -> void:
	if not _can_drop_data(at_position, data):
		return
	var dragged_id := int(data.get("tile_id", -1))
	var drop_right: bool = at_position.x > size.x * 0.5
	tile_dropped.emit(dragged_id, int(tile.id), drop_right)

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if rect.size.x <= 2.0 or rect.size.y <= 2.0:
		return
	var card := rect.grow(-2.0)
	if _drag_hidden:
		_draw_drag_placeholder(card)
		return
	# Drop shadow
	var shadow := StyleBoxFlat.new()
	shadow.bg_color = Color(0, 0, 0, 0.35)
	shadow.set_corner_radius_all(8)
	draw_style_box(shadow, Rect2(card.position + Vector2(2, 3), card.size))
	if face_down or tile == null:
		_draw_back(card)
	else:
		_draw_face(card)

func _draw_drag_placeholder(card: Rect2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.96, 0.78, 0.36, 0.05)
	sb.border_color = Color(0.96, 0.78, 0.36, 0.42)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	draw_style_box(sb, card)
	var font := _font()
	var font_size := int(card.size.y * 0.13)
	if font_size < 11:
		font_size = 11
	_draw_centered("拖动中", card.get_center(), font_size, Color(0.96, 0.78, 0.36, 0.55), font)

func _draw_back(card: Rect2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = BACK_COLOR
	sb.border_color = BACK_BORDER if (not _hovered or not clickable) else Color("#ffe08a")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	draw_style_box(sb, card)
	var inner := card.grow(-7.0)
	var sb_inner := StyleBoxFlat.new()
	sb_inner.bg_color = BACK_COLOR
	sb_inner.border_color = BACK_INNER
	sb_inner.set_border_width_all(2)
	sb_inner.set_corner_radius_all(5)
	draw_style_box(sb_inner, inner)
	var font := _font()
	var font_size := int(card.size.y * 0.26)
	if font_size < 10:
		font_size = 10
	_draw_centered("六華", card.get_center(), font_size, BACK_BORDER, font)
	# small star accents top and bottom
	var small_size := int(card.size.y * 0.11)
	if small_size >= 8:
		_draw_centered("★", Vector2(card.get_center().x, card.position.y + card.size.y * 0.16), small_size, BACK_INNER.lightened(0.35), font)
		_draw_centered("★", Vector2(card.get_center().x, card.position.y + card.size.y * 0.84), small_size, BACK_INNER.lightened(0.35), font)

func _draw_face(card: Rect2) -> void:
	var border_color := FACE_BORDER
	var border_width := 2
	if selected:
		border_color = SELECTED_BORDER
		border_width = 4
	elif clickable and _hovered:
		border_color = Color("#ffd257")
		border_width = 3
	elif clickable:
		border_color = Color("#c79a4b")
		border_width = 2
	var sb := StyleBoxFlat.new()
	sb.bg_color = FACE_COLOR
	sb.border_color = border_color
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(8)
	draw_style_box(sb, card)
	var font := _font()
	var num_size := int(min(card.size.x * 0.52, card.size.y * 0.34))
	if num_size < 10:
		num_size = 10
	var mid_y := card.position.y + card.size.y * 0.5
	var top_center := Vector2(card.get_center().x, card.position.y + card.size.y * 0.255)
	var bottom_center := Vector2(card.get_center().x, card.position.y + card.size.y * 0.745)
	_draw_centered(str(int(tile.top)), top_center, num_size, TOP_COLOR, font)
	_draw_centered(str(int(tile.bottom)), bottom_center, num_size, BOTTOM_COLOR, font)
	# Divider
	draw_line(
		Vector2(card.position.x + card.size.x * 0.18, mid_y),
		Vector2(card.position.x + card.size.x * 0.82, mid_y),
		Color(0.42, 0.31, 0.19, 0.45), 1.5
	)
	if tile.is_star():
		var star_size := int(card.size.y * 0.2)
		if star_size < 9:
			star_size = 9
		# small face-coloured disc behind the star so the divider does not cut it
		draw_circle(Vector2(card.get_center().x, mid_y), float(star_size) * 0.62, FACE_COLOR)
		_draw_centered("★", Vector2(card.get_center().x, mid_y), star_size, STAR_COLOR, font)

func _font() -> Font:
	var font := get_theme_font("font", "Label")
	if font == null:
		font = ThemeDB.fallback_font
	return font

func _draw_centered(text: String, center: Vector2, font_size: int, color: Color, font: Font) -> void:
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var ascent := font.get_ascent(font_size)
	var descent := font.get_descent(font_size)
	var pos := Vector2(center.x - text_size.x * 0.5, center.y + (ascent - descent) * 0.5)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
