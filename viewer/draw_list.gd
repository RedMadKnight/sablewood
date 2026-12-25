# What is to be drawn on a canvas item, gathered first and drawn anew only when it is another than what stands
# there (the marks over the world and the minimap were drawn each frame, also when nothing had moved).
# Its calls are the canvas item's own.
extends RefCounted

var _calls := []
var _was := []


func begin() -> void:
	_calls = []


## True when what was gathered since begin() is not what was drawn last.
func changed() -> bool:
	if _calls == _was:
		return false
	_was = _calls
	return true


func draw_on(item: CanvasItem) -> void:
	for c in _was:
		item.callv(c[0], c[1])


func draw_set_transform(at: Vector2, angle: float, scale: Vector2) -> void:
	_calls.append([&"draw_set_transform", [at, angle, scale]])


func draw_rect(r: Rect2, color: Color, filled := true, width := -1.0) -> void:
	_calls.append([&"draw_rect", [r, color, filled, width]])


func draw_circle(at: Vector2, radius: float, color: Color) -> void:
	_calls.append([&"draw_circle", [at, radius, color]])


func draw_texture_rect(t: Texture2D, r: Rect2, tile: bool) -> void:
	_calls.append([&"draw_texture_rect", [t, r, tile]])


func draw_colored_polygon(points: PackedVector2Array, color: Color, uvs := PackedVector2Array(), t: Texture2D = null) -> void:
	_calls.append([&"draw_colored_polygon", [points.duplicate(), color, uvs, t]])


func draw_polyline(points: PackedVector2Array, color: Color, width: float) -> void:
	_calls.append([&"draw_polyline", [points.duplicate(), color, width]])


func draw_string(font: Font, at: Vector2, text: String, align: HorizontalAlignment, width: float, px: int, color: Color) -> void:
	_calls.append([&"draw_string", [font, at, text, align, width, px, color]])


func draw_string_outline(font: Font, at: Vector2, text: String, align: HorizontalAlignment, width: float, px: int, outline: int, color: Color) -> void:
	_calls.append([&"draw_string_outline", [font, at, text, align, width, px, outline, color]])
