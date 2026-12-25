extends RefCounted
# What every key, mouse button and pad button does: one table, asked by the hero, the bar and the
# windows, changed by the player on the options' pages (ui_controls.gd).
#
#   const Controls = preload("res://viewer/controls.gd")
#   Controls.setup(Game.settings, Game.SETTINGS_PATH)    once, before the first question
#   Controls.pressed(event, "evade")                     this event is the evade's press
#   Controls.held("move_left")                           it is down now
#   Controls.way()                                       the way keys and stick ask for
#   Controls.key_of("evade"), Controls.pad_of("evade")   what it is bound to, for the prompts
#
# FROM THE GAME: the actions' names (string list 4117 GameOptions, `label`), the keys' names (4132
# KeyNames) and the stick's numbers (the globals' flController..., set by take_globals).
# OURS: the bindings a player starts with. The game keeps them in its settings, not in its records;
# the bar's are those its screen shows. Each is a rule "controls.<action>": "key, second key, pad".
#
# A key is written as KeyNames writes it where the two differ ("MOUSE1", "WHEELUP"), else as Godot
# names it ("Space", "Shift+C"). A pad's button is named by its place, as in the game: button1 the
# lower, button2 the right, button3 the left, button4 the upper one, l1 r1 l2 r2 l3 r3, up down left
# right, back, start.

const Rules = preload("res://viewer/rules.gd")

const TEXTS := 4117
const SECTION := "controls"

# name: [group, label in TEXTS, key, second key, pad]
const ACTIONS := {
	"move_forward": ["gameplay", "HotKeyMoveForward", "W", "Up", ""],
	"move_backward": ["gameplay", "HotKeyMoveBackward", "S", "Down", ""],
	"move_left": ["gameplay", "HotKeyMoveLeft", "A", "Left", ""],
	"move_right": ["gameplay", "HotKeyMoveRight", "D", "Right", ""],
	"primary": ["gameplay", "HotKeyCombinedMovePS_Interact", "MOUSE1", "", "button1"],
	"strike": ["gameplay", "HotKeyPrimarySkill2", "MOUSE2", "", "button3"],
	"skill1": ["gameplay", "HotKeyPrimarySkill3", "1", "MOUSE3", "button4"],
	"skill2": ["gameplay", "HotKeyPrimarySkill4", "2", "", "r1"],
	"skill3": ["gameplay", "HotKeySecondarySkill1", "3", "", "l2"],
	"skill4": ["gameplay", "HotKeySecondarySkill2", "4", "", "r2"],
	"potion": ["gameplay", "HotKeyUseItem", "Q", "", "l1"],
	"evade": ["gameplay", "HotKeyEvade", "Space", "", "button2"],
	"target_lock": ["gameplay", "HotkeyTargetLock", "", "", "r3"],
	"equippables": ["general", "HotkeyEquippablesPanel", "C", "I", "start"],
	"class_screen": ["general", "HotKeyClassScreen", "Shift+C", "", ""],
	"abilities": ["general", "HotKeySkillTree", "K", "", ""],
}
const GROUPS := [["gameplay", "HotKeyGameplayHeader"], ["general", "HotKeyGeneralHeader"]]
const COLUMNS := ["key", "key2", "pad"]

# These always work, whatever the player binds: a page can always be left. They cannot be bound.
const FIXED_KEYS := ["Escape", "F11"]
const FIXED_PAD := []

const PAD_BUTTONS := {"button1": JOY_BUTTON_A, "button2": JOY_BUTTON_B, "button3": JOY_BUTTON_X, "button4": JOY_BUTTON_Y,
	"l1": JOY_BUTTON_LEFT_SHOULDER, "r1": JOY_BUTTON_RIGHT_SHOULDER, "l3": JOY_BUTTON_LEFT_STICK, "r3": JOY_BUTTON_RIGHT_STICK,
	"up": JOY_BUTTON_DPAD_UP, "down": JOY_BUTTON_DPAD_DOWN, "left": JOY_BUTTON_DPAD_LEFT, "right": JOY_BUTTON_DPAD_RIGHT,
	"back": JOY_BUTTON_BACK, "start": JOY_BUTTON_START}
const PAD_AXES := {"l2": JOY_AXIS_TRIGGER_LEFT, "r2": JOY_AXIS_TRIGGER_RIGHT}
const MOUSE := {"MOUSE1": MOUSE_BUTTON_LEFT, "MOUSE2": MOUSE_BUTTON_RIGHT, "MOUSE3": MOUSE_BUTTON_MIDDLE, "MOUSE4": MOUSE_BUTTON_XBUTTON1,
	"MOUSE5": MOUSE_BUTTON_XBUTTON2, "WHEELUP": MOUSE_BUTTON_WHEEL_UP, "WHEELDOWN": MOUSE_BUTTON_WHEEL_DOWN}
const MODIFIERS := [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]

static var swap_sticks := false
static var _bound := {}          # action -> {key, key2, pad}
static var _cfg: ConfigFile = null
static var _path := ""
static var changes := 0          # counts the bindings' changes, for who shows them
static var _trigger_down := {}   # "device:l2" -> true: a trigger is a button, pressed once a pull
static var _pull := [0, []]      # the last motion event asked about (its id) and what it was: many ask about one event

# The stick's numbers, from the globals (take_globals). These stand until they are read.
static var dead_zone := 0.25
static var facing_zone := 0.52
static var full_zone := 0.9
static var least_speed := 0.2
static var rebound_zone := 0.75
static var rebound_seconds := 0.05
static var close_range := 2.67
static var _rebound_until := 0   # ms
static var _was_far := false


# ---- the bindings ----

static func setup(cfg: ConfigFile, path: String) -> void:
	_cfg = cfg
	_path = path
	_bound.clear()
	_trigger_down.clear()
	for a in ACTIONS:
		var d := defaults_of(a)
		for c in COLUMNS:
			if cfg != null:
				d[c] = _known(c, String(cfg.get_value(SECTION, "%s.%s" % [a, c], d[c])), String(d[c]))
		_bound[a] = d
	swap_sticks = cfg != null and bool(cfg.get_value(SECTION, "swap_sticks", false))


static func _ready_table() -> void:
	if _bound.is_empty():
		setup(_cfg, _path)


## What an action starts with: the rule "controls.<action>", else the table above.
static func defaults_of(action: String) -> Dictionary:
	var a: Array = ACTIONS[action]
	var parts := Rules.text("controls." + action, "%s, %s, %s" % [a[2], a[3], a[4]]).split(",")
	var out := {}
	for i in COLUMNS.size():
		out[COLUMNS[i]] = _known(COLUMNS[i], parts[i].strip_edges() if i < parts.size() else "", String(a[2 + i]))
	return out


# A binding that names no key or button (a file changed by hand) gives way to `other`.
static func _known(column: String, text: String, other: String) -> String:
	if text == "":
		return ""
	if column == "pad":
		return text if PAD_BUTTONS.has(text) or PAD_AXES.has(text) else other
	return text if MOUSE.has(_bare(text)) or OS.find_keycode_from_string(_bare(text)) != KEY_NONE else other


static func _bare(text: String) -> String:
	return text.get_slice("+", text.get_slice_count("+") - 1)


static func key_of(action: String, second := false) -> String:
	_ready_table()
	return String(_bound.get(action, {}).get("key2" if second else "key", ""))


static func pad_of(action: String) -> String:
	_ready_table()
	return String(_bound.get(action, {}).get("pad", ""))


static func binding(action: String, column: String) -> String:
	_ready_table()
	return String(_bound.get(action, {}).get(column, ""))


## Binds; "" takes the binding away. One key does one thing: the action that had it loses it, and
## its name is returned ("" none), for the page to tell the player.
static func bind(action: String, column: String, text: String) -> String:
	_ready_table()
	var lost := ""
	if text != "":
		for a in _bound:
			for c in COLUMNS:
				if (c == "pad") == (column == "pad") and _bound[a][c] == text and not (a == action and c == column):
					_bound[a][c] = ""
					_keep(a, c)
					if a != action:
						lost = a
	_bound[action][column] = text
	changes += 1
	_keep(action, column)
	_save()
	return lost


## The first bindings back: the keys' (pad false) or the pad's.
static func reset(pad: bool) -> void:
	_ready_table()
	changes += 1
	for a in ACTIONS:
		var d := defaults_of(a)
		for c in COLUMNS:
			if (c == "pad") == pad:
				_bound[a][c] = d[c]
				if _cfg != null and _cfg.has_section_key(SECTION, "%s.%s" % [a, c]):
					_cfg.erase_section_key(SECTION, "%s.%s" % [a, c])
	if pad:
		set_swap_sticks(false)
	_save()


static func set_swap_sticks(on: bool) -> void:
	swap_sticks = on
	if _cfg != null:
		_cfg.set_value(SECTION, "swap_sticks", on)
	_save()


# Only what differs from the start is kept, so a changed rule still reaches the player.
static func _keep(action: String, column: String) -> void:
	if _cfg == null:
		return
	var k := "%s.%s" % [action, column]
	if _bound[action][column] != defaults_of(action)[column]:
		_cfg.set_value(SECTION, k, _bound[action][column])
	elif _cfg.has_section_key(SECTION, k):
		_cfg.erase_section_key(SECTION, k)


static func _save() -> void:
	if _cfg != null and _path != "":
		_cfg.save(_path)


# ---- events ----

## The binding an event stands for: ["key", "Shift+C"], ["pad", "l2"], or [] when it is no press.
static func read(e: InputEvent) -> Array:
	if e is InputEventKey:
		var k := e as InputEventKey
		if not k.pressed or k.echo or k.keycode in MODIFIERS or k.keycode == KEY_NONE:
			return []
		return ["key", _modified(k) + OS.get_keycode_string(k.keycode)]
	if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
		for n in MOUSE:
			if MOUSE[n] == (e as InputEventMouseButton).button_index:
				return ["key", _modified(e as InputEventMouseButton) + n]
	if e is InputEventJoypadButton and (e as InputEventJoypadButton).pressed:
		for n in PAD_BUTTONS:
			if PAD_BUTTONS[n] == (e as InputEventJoypadButton).button_index:
				return ["pad", n]
	if e is InputEventJoypadMotion:
		if _pull[0] != e.get_instance_id():
			_pull = [e.get_instance_id(), _pulled(e as InputEventJoypadMotion)]
		return _pull[1]
	return []


# A trigger held is no new press: only the event that takes it past the pull is one.
static func _pulled(m: InputEventJoypadMotion) -> Array:
	for n in PAD_AXES:
		if PAD_AXES[n] == m.axis:
			var k := "%d:%s" % [m.device, n]
			if m.axis_value < _trigger():
				_trigger_down.erase(k)
			elif not _trigger_down.has(k):
				_trigger_down[k] = true
				return ["pad", n]
	return []


static func _trigger() -> float:
	return Rules.num("controls.trigger_pull", 0.3)


static func _modified(e: InputEventWithModifiers) -> String:
	return ("Ctrl+" if e.ctrl_pressed else "") + ("Alt+" if e.alt_pressed else "") + ("Shift+" if e.shift_pressed else "")


## Whether this event presses the action. A key bound alone also answers with a modifier held
## (one runs and drinks with Shift down), unless that pair is bound to something itself.
static func pressed(e: InputEvent, action: String) -> bool:
	var r := read(e)
	return not r.is_empty() and action_of(r) == action


## The action a binding (read()) belongs to, "" none.
static func action_of(r: Array) -> String:
	_ready_table()
	if r.is_empty():
		return ""
	for text in ([r[1]] if r[0] == "pad" or r[1] == _bare(r[1]) else [r[1], _bare(r[1])]):
		for a in _bound:
			if r[0] == "pad":
				if _bound[a].pad == text:
					return a
			elif _bound[a].key == text or _bound[a].key2 == text:
				return a
	return ""


## Whether the action is held down now, by any of its three bindings.
static func held(action: String) -> bool:
	_ready_table()
	var b: Dictionary = _bound.get(action, {})
	for c in ["key", "key2"]:
		if _key_down(String(b.get(c, ""))):
			return true
	return pad_held(action)


static func pad_held(action: String) -> bool:
	var p := pad_of(action)
	for id in pads():
		if PAD_BUTTONS.has(p) and Input.is_joy_button_pressed(id, PAD_BUTTONS[p]):
			return true
		if PAD_AXES.has(p) and Input.get_joy_axis(id, PAD_AXES[p]) >= _trigger():
			return true
	return false


static func _key_down(text: String) -> bool:
	if text == "":
		return false
	for part in text.split("+"):
		if MOUSE.has(part):
			if not Input.is_mouse_button_pressed(MOUSE[part]):
				return false
		elif not Input.is_key_pressed(OS.find_keycode_from_string(part)):
			return false
	return true


## The key as the string list KeyNames has it ("SPACE", "MOUSE1"), "" for a pair.
static func game_key(text: String) -> String:
	const NAMES := {"Enter": "RETURN", "Backspace": "BACK", "Minus": "MINUS", "Equal": "EQUALS", "PageUp": "PRIOR", "PageDown": "NEXT",
		"CapsLock": "CAPITAL", "Comma": "COMMA", "Period": "PERIOD", "WHEELUP": "MOUSEWHEELUP", "WHEELDOWN": "MOUSEWHEELDOWN"}
	return "" if text.contains("+") else String(NAMES.get(text, text.to_upper()))


## The pads to ask; with none known the first device, at rest unless events were made up for it (a check).
const MADE_UP := -7      # the device of the mouse and the keys the pad stands for (pad_windows.gd)
static func pads() -> Array:
	var on := Input.get_connected_joypads()
	return on if not on.is_empty() else [0]


# ---- the stick ----

## The globals' record (its ptContent[0]).
static func take_globals(of: Dictionary) -> void:
	dead_zone = float(of.get("flControllerRadialDeadZone", dead_zone))
	facing_zone = float(of.get("flControllerMoveFacingZone", facing_zone))
	full_zone = float(of.get("flControllerMaxMoveThreshold", full_zone))
	least_speed = float(of.get("flControllerMinMoveSpeedPercent", least_speed))
	rebound_zone = float(of.get("flControllerReboundDetectionZone", rebound_zone))
	rebound_seconds = float(of.get("nControllerReboundDuration", rebound_seconds * 1000.0)) / 1000.0
	close_range = float(of.get("flControllerAutoTargetingCloseRange", close_range))


## How far a foe is looked for by the lower button and the lock (m). OURS.
static func lock_reach() -> float:
	return Rules.num("controls.aim_far", 15.0)


static func stick(right := false) -> Vector2:
	if swap_sticks:
		right = not right
	var most := Vector2.ZERO
	for id in pads():
		var v := Vector2(Input.get_joy_axis(id, JOY_AXIS_RIGHT_X if right else JOY_AXIS_LEFT_X),
			-Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y if right else JOY_AXIS_LEFT_Y))
		if v.length() > most.length():
			most = v
	return most


## What a push of the stick asks for: {way (x right, y forward; zero at rest), speed 0 to 1}. Pushed a
## little he only turns (speed 0); from facing_zone on he walks, faster the farther it is pushed.
## A stick let go springs over to the other side: for a moment after a far push only a far one counts.
static func move_of(v: Vector2, now_ms: int) -> Dictionary:
	var far := minf(v.length(), 1.0)
	if far >= rebound_zone:
		_was_far = true
	elif _was_far:
		_was_far = false
		_rebound_until = now_ms + int(rebound_seconds * 1000.0)
	var rest := dead_zone if now_ms >= _rebound_until else maxf(dead_zone, Rules.num("controls.rebound_dead_zone", 0.7))
	if far < rest:
		return {"way": Vector2.ZERO, "speed": 0.0}
	if far < facing_zone:
		return {"way": v.normalized(), "speed": 0.0}
	return {"way": v.normalized(), "speed": lerpf(least_speed, 1.0, clampf((far - facing_zone) / maxf(full_zone - facing_zone, 0.01), 0.0, 1.0))}


## The way asked for now: the keys' at full speed, else the stick's.
static func way() -> Dictionary:
	var k := Vector2(float(held("move_right")) - float(held("move_left")), float(held("move_forward")) - float(held("move_backward")))
	if k != Vector2.ZERO:
		return {"way": k.normalized(), "speed": 1.0, "pad": false}
	var out := move_of(stick(), Time.get_ticks_msec())
	out["pad"] = true
	return out


# ---- what a pad's blow is meant for ----

## Of `foes` ([{at: Vector3, radius, any}]) the one a blow from `from` towards `way` is for, -1 none.
## Near him (close_range, the globals') anything counts, the nearest first; farther, what lies in a
## cone round the way, which widens while it is empty. `kept` (an index) stays the target while it is
## within the sticky angle. OURS (rules controls.aim_...): the cone's angles; the game's data name none.
static func aim(foes: Array, from: Vector3, way_to: Vector3, reach: float, kept := -1) -> int:
	var flat := Vector2(way_to.x, way_to.y).normalized()
	var rows := []
	for i in foes.size():
		var d := Vector2(foes[i].at.x - from.x, foes[i].at.y - from.y)
		var gap := maxf(0.0, d.length() - float(foes[i].get("radius", 0.0)))
		var off := 0.0 if flat == Vector2.ZERO or d.length() < 1e-3 else rad_to_deg(absf(flat.angle_to(d)))
		if gap <= maxf(reach, close_range):
			rows.append([i, gap, off])
	for r in rows:
		if r[0] == kept and r[2] <= Rules.num("controls.aim_sticky", 90.0) * 0.5:
			return kept
	var best := -1
	var least := INF
	for r in rows:
		if r[1] <= close_range and r[2] <= 90.0 and r[1] < least:
			best = r[0]
			least = r[1]
	if best >= 0:
		return best
	var half := Rules.num("controls.aim_cone", 20.0) * 0.5
	var most := Rules.num("controls.aim_cone_most", 60.0) * 0.5
	while true:
		for r in rows:
			if r[2] <= half and r[1] < least:
				best = r[0]
				least = r[1]
		if best >= 0 or half >= most:
			return best
		half = minf(most, half + 5.0)
	return -1
