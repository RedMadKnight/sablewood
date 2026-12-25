extends Node
# The pad in the windows, the talks and the menus. All of them are made for the mouse, so the pad moves the
# pointer: a push of the left stick or the cross takes it to the next thing that can be clicked that way, button1
# clicks, button3 clicks with the right button, button2 is Escape, the right stick turns the wheel. One place for
# every window, none of which knows of the pad.
# Only while the hero does not take the pad himself (hero.gd evade_wanted) or there is no hero.
# Ours: the whole of it; the pauses of a held push (rules "controls.window_...").

const Rules = preload("res://viewer/rules.gd")
const Controls = preload("res://viewer/controls.gd")

const CROSS := {JOY_BUTTON_DPAD_LEFT: Vector2.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2.RIGHT, JOY_BUTTON_DPAD_UP: Vector2.UP, JOY_BUTTON_DPAD_DOWN: Vector2.DOWN}
var _way := Vector2.ZERO      # the push held
var _again := 0.0             # s to its next step
var _wheel := 0.0
var _down := {}               # the pad's button -> the mouse's, while it is down


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Whether the pad is the windows' now.
func active() -> bool:
	var h = _hero(get_tree().current_scene)
	return h == null or not h.evade_wanted()


func _hero(scene) -> Node:
	for of in [scene, scene.get("view") if scene != null and "view" in scene else null]:
		if of != null and is_instance_valid(of) and "hero" in of:
			var h = of.get("hero")
			if h is Node and is_instance_valid(h) and (h as Node).is_inside_tree() and h.has_method("evade_wanted"):
				return h
	return null


func _input(e: InputEvent) -> void:
	if not (e is InputEventJoypadButton):
		return
	var b := (e as InputEventJoypadButton).button_index
	if not e.pressed:
		if _down.has(b):      # let go wherever the pad is by then: no button of the mouse stays down
			_click(_down[b], false)
			_down.erase(b)
			get_viewport().set_input_as_handled()
		return
	if not active() or _binding():
		return
	match b:
		JOY_BUTTON_A, JOY_BUTTON_X:
			_down[b] = MOUSE_BUTTON_LEFT if b == JOY_BUTTON_A else MOUSE_BUTTON_RIGHT
			_click(_down[b], true)
		JOY_BUTTON_B:
			for down in [true, false]:
				var k := InputEventKey.new()
				k.keycode = KEY_ESCAPE
				k.physical_keycode = KEY_ESCAPE
				k.pressed = down
				k.device = Controls.MADE_UP
				Input.parse_input_event(k)
		_:
			return      # the cross is asked each frame; the rest is the bindings'
	get_viewport().set_input_as_handled()


# The options wait for a button to bind (ui_controls.gd): every one of them is theirs.
func _binding() -> bool:
	for n in get_tree().get_nodes_in_group("binding"):
		if n.is_waiting():
			return true
	return false


func _process(dt: float) -> void:
	var way := Vector2.ZERO
	for id in Controls.pads():
		for b in CROSS:
			if Input.is_joy_button_pressed(id, b):
				way = CROSS[b]
	if way == Vector2.ZERO:
		var s := Controls.stick()
		if s.length() >= Controls.facing_zone:
			way = Vector2(signf(s.x), 0) if absf(s.x) > absf(s.y) else Vector2(0, -signf(s.y))
	var turn := Controls.stick(true).y
	if (way == Vector2.ZERO and absf(turn) < Controls.facing_zone) or not active() or _binding():
		_way = Vector2.ZERO
		_wheel = 0.0
		return
	if way != _way:
		_way = way
		_again = Rules.num("controls.window_first", 0.4)
		step(way)
	elif way != Vector2.ZERO:
		_again -= dt
		if _again <= 0.0:
			_again = Rules.num("controls.window_repeat", 0.2)
			step(way)
	if absf(turn) >= Controls.facing_zone:
		_wheel -= dt
		if _wheel <= 0.0:
			_wheel = Rules.num("controls.window_wheel", 0.08)
			for down in [true, false]:
				_click(MOUSE_BUTTON_WHEEL_UP if turn > 0.0 else MOUSE_BUTTON_WHEEL_DOWN, down)


## The pointer to the next thing that way; it stays where there is none. At the edge of a list that goes on
## that way, the list is moved first.
func step(way: Vector2) -> void:
	var at := get_viewport().get_mouse_position()
	var some := places()
	var i := next(some.map(func(c): return (c as Control).get_global_rect()), at, way)
	var box := _list_of(some, at)
	if box != null and way.y != 0.0 and (i < 0 or not box.is_ancestor_of(some[i])):
		var was := box.scroll_vertical
		box.scroll_vertical += int(way.y * box.size.y * 0.3)
		if box.scroll_vertical != was:
			await get_tree().process_frame
			some = places()
			i = next(some.map(func(c): return (c as Control).get_global_rect()), at - Vector2(0, box.scroll_vertical - was), way)
	if i >= 0:
		_point((some[i] as Control).get_global_rect().get_center())


# The list the thing under the pointer is in, null none.
static func _list_of(some: Array, at: Vector2) -> ScrollContainer:
	for c: Control in some:
		if c.get_global_rect().has_point(at):
			var p := c.get_parent()
			while p != null:
				if p is ScrollContainer:
					return p
				p = p.get_parent()
	return null


## Of `rects` the one to go to from `at`: ahead that way, the nearest, one to the side counting as farther.
## With the pointer on none of them (a window just opened), the nearest of all. -1: none.
static func next(rects: Array, at: Vector2, way: Vector2) -> int:
	var on := Rect2(at, Vector2.ZERO)
	var inside := false
	for r in rects:
		if (r as Rect2).has_point(at) and (not inside or r.get_area() < on.get_area()):
			on = r
			inside = true
	var best := -1
	var least := INF
	for i in rects.size():
		var r: Rect2 = rects[i]
		if inside and r == on:
			continue
		var d := r.get_center() - on.get_center()
		var ahead := d.dot(way)
		if inside and ahead <= 1.0:
			continue
		# how far apart they lie across the way: nothing when they overlap there
		var across := Vector2(absf(way.y), absf(way.x))
		var apart := maxf(0.0, maxf((r.position - on.end).dot(across), (on.position - r.end).dot(across)))
		var far := (ahead + (3.0 if way.y == 0.0 else 0.5) * apart + 0.2 * absf(d.dot(across))) if inside else d.length()
		# one that begins beside him, not ahead, and lies apart is another row's: only when nothing else is there
		var gap := (r.position - on.end).dot(way) if way.x + way.y > 0.0 else (on.position - r.end).dot(-way)
		if inside and apart > 0.0 and gap < -1.0:
			far += 10000.0
		if far < least:
			best = i
			least = far
	return best


## What can be clicked now: buttons and whatever listens for the mouse, that shows and that a click would meet
## (nothing of another window lies over its middle).
func places() -> Array:
	var some := []
	var solid := []      # [canvas layer, turn of drawing, control]: all that stop or take the pointer
	var view := get_viewport().get_visible_rect()
	var stack: Array = [[get_tree().root, 0]]
	while not stack.is_empty():
		var top: Array = stack.pop_back()
		var n: Node = top[0]
		var layer: int = top[1]
		if n is Node3D or (n is CanvasItem and not (n as CanvasItem).visible) or (n is CanvasLayer and not (n as CanvasLayer).visible) or n is SubViewport or (n is Window and n != get_tree().root):
			continue
		if n is CanvasLayer:
			layer = (n as CanvasLayer).layer
		if n is Control and (n as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			solid.append([layer, solid.size(), n])
			if _clicked(n):
				var r := (n as Control).get_global_rect()
				if r.size.x >= 4.0 and r.size.y >= 4.0 and view.has_point(r.get_center()) and _uncut(n, r.get_center()):
					some.append(n)
		var of := n.get_children()
		of.reverse()      # the first child is taken, and drawn, first
		for c in of:
			stack.append([c, layer])
	solid.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] > b[1]))
	# the bar, the globes and the map are no part of a window: the pad steps past them (a lit globe near the
	# pointer held it away from a talk's list)
	var hud = get_tree().get_first_node_in_group("hud")
	# a board that only holds what can be clicked (the skill tree under its nodes) is no place itself
	var holds := {}
	for c: Control in some:
		var over := c.get_parent()
		while over != null:
			holds[over] = true
			over = over.get_parent()
	return some.filter(func(c: Control):
		if holds.has(c) and not c is BaseButton:
			return false
		if hud != null and hud.is_ancestor_of(c):
			return false
		var at := c.get_global_rect().get_center()
		for s in solid:
			if (s[2] as Control).get_global_rect().has_point(at) and _uncut(s[2], at):
				return s[2] == c or c.is_ancestor_of(s[2])
		return false)


static func _clicked(c: Control) -> bool:
	if c.mouse_filter == Control.MOUSE_FILTER_IGNORE or c is SubViewportContainer or c is ScrollContainer or c is ScrollBar:
		return false
	if c is BaseButton:
		return not (c as BaseButton).disabled
	return c is LineEdit or c is Slider or not c.gui_input.get_connections().is_empty() or c.has_method("_gui_input")


# Not scrolled out of a box that cuts it.
static func _uncut(c: Control, at: Vector2) -> bool:
	var p := c.get_parent()
	while p is Control:
		if ((p as Control).clip_contents or p is ScrollContainer) and not (p as Control).get_global_rect().has_point(at):
			return false
		p = p.get_parent()
	return true


func _point(at: Vector2) -> void:
	get_viewport().warp_mouse(at)
	var m := InputEventMouseMotion.new()
	m.device = Controls.MADE_UP
	m.position = get_viewport().get_screen_transform() * at
	m.global_position = m.position
	Input.parse_input_event(m)


func _click(button: MouseButton, down: bool) -> void:
	var m := InputEventMouseButton.new()
	m.button_index = button
	m.pressed = down
	m.device = Controls.MADE_UP
	m.position = get_viewport().get_screen_transform() * get_viewport().get_mouse_position()
	m.global_position = m.position
	if button <= MOUSE_BUTTON_MIDDLE and down:
		m.button_mask = MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT
	Input.parse_input_event(m)
