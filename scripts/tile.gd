extends RefCounted

## One Rikka domino tile. A tile has two sides (top / bottom) holding numbers 1..6.
## Flipping swaps top and bottom. A tile whose two numbers are equal is a star tile.

var id: int
var top: int
var bottom: int

func _init(p_id: int = -1, p_top: int = 0, p_bottom: int = 0) -> void:
	id = p_id
	top = p_top
	bottom = p_bottom

func is_star() -> bool:
	return top == bottom

func flip() -> void:
	var tmp := top
	top = bottom
	bottom = tmp

func flipped():
	return get_script().new(id, bottom, top)

func to_dict() -> Dictionary:
	return {"id": id, "top": top, "bottom": bottom, "star": is_star()}
