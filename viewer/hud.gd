extends Control
# Play's HUD from the game's own dialogs (docs/11_ui.md, HUD): the objective tracker
# (ObjectiveTracker, 271765: a quest_template entry, its name and objective_template lines) and the
# minimap (Minimap, 4016: its frame, the area's name, the time-of-day icon, the clock).
#
# The minimap's map: each loaded scene's own minimap mask (texture mmap_<scene name>, white where
# the way is open), drawn at the scene's place and coloured as parchment, turned so that the
# camera's forward is up, the hero's arrow in the middle.
# Ours (not read): the colours (picked from the game's picture of the prologue), the scale
# (MAP_METRES across the map window), the arrow's drawing.

const Steps = preload("res://viewer/frame_steps.gd")
const UiDialog = preload("res://viewer/ui_dialog.gd")
const Weather = preload("res://viewer/weather.gd")
const Rules = preload("res://viewer/rules.gd")
const Pool = preload("res://viewer/pool.gd")
const Controls = preload("res://viewer/controls.gd")
const GameText = preload("res://viewer/game_text.gd")
const TRACKER := 271765
const MINIMAP := 4016
# The bottom bar: the game's ActionBar dialog. It holds three layouts of one template (PlayerLeft,
# PlayerAlternate, PlayerRight: the bar's place from the game's options and couch co-op); shown here
# is the centred one. Of its parts the standing ones are shown (ACTIONBAR_SHOWN): the health and
# resource globes, the skill bar with the experience bar, the frame's sculptures, the potion and
# evade buttons. The rest the game turns on by events (toasts, low-health vignette, globe states,
# mount and class widgets) and stays off.
# Ours: the choice of the centred layout, and its patch: its eHorizontalAnchoring 3 with nWidth 953
# reads here as "stretched" and is set to centred.
# The globes' liquids and what the mouse reads over them: hud_globes.gd.
# Not done: the bar's states the game turns on by events (low resource, fortify, barrier, the injured life).
const ACTIONBAR := 48932
const ACTIONBAR_LAYOUT := "PlayerAlternate"
const ACTIONBAR_SHOWN := ["HealthBall", "ManaBall", "FrameSculptureDemon", "FrameSculptureAngel",
	"MiniButton_Potion", "MiniButton_Evade", "SkillBarContainer", "Character"]
# The rogue's pips: the centred layout sets them level and in the middle, but the side layout's own offsets are left under
# it (nRight -24, the marks' nBottom 8, 36, 64, a step each); ours: they count for nothing here.
const ACTIONBAR_PATCH := {"PlayerAlternate": {"eHorizontalAnchoring": 1, "nLeft": 0, "nRight": 0}, "Rogue_Pips": {"nRight": 0},
	"Rogue_Pip1": {"nBottom": 0}, "Rogue_Pip2": {"nBottom": 0}, "Rogue_Pip3": {"nBottom": 0}}
# Inside the shown parts, what the game turns on by state: mount and class widgets, glows, the
# fortify and low-resource overlays, the depth-prepass pieces (drawn for the globes' 3D liquid,
# which is not made here), the paragon and max-level bars, the co-op player marks.
const ACTIONBAR_HIDDEN := ["Mount_Elements", "Barbarian_Pips", "SkillGlowStack", "LowResource", "UnlimitedResourceBallActor",
	"ResourceDivider", "ManaBallFrame_Warlock_Divider", "HealthFortified", "HealthFortifiedTotal", "LocalPlayerIndicator",
	"StatusIndicator", "DeathStatus", "AltLevel", "CharacterTextBinding", "CharacterButton_level_paragon",
	"CharacterButton_level_paragon_partition", "ParagonExperience", "MaxLevel",
	"HealthBallBackground_Depth_Prepass", "ResourceBackground_Depth_Prepass", "BlackOverlay_Depth_Prepass",
	# a slot's own states (active buff, stacks, cooldown, the stolen-skill effect)
	"buffactive", "bars", "timer_visual", "rechargetimer_visual", "Mephisto_SkillSteal_VFX", "buffstack", "textstackcount",
	"timertext", "SkillSlotLockedText",
	# the globes' click catchers (buttons without a picture, drawn here as plain squares)
	"HealthBall_ClickEater", "ManaBall_ClickEater"]
# Ours: the globes' backgrounds are square pictures the game shows through the round liquid; here
# they are cut to the circle.
const ROUND_PARTS := ["HealthBallBackground", "ResourceBackground"]
const ROUND_SHADER := "shader_type canvas_item;\nvoid fragment() { COLOR.a *= 1.0 - smoothstep(0.40, 0.42, distance(UV, vec2(0.5))); }"
# Ours: a flat disc in the globe, filled from the bottom (life: `life`, 0..1; resource: the hero's). It is seen until
# hud_globes.gd has read the liquid of the game's globe actors (HealthBallActor, ResourceBallActor), or without one.
const LIFE_SHADER := "shader_type canvas_item;\nuniform float fill = 1.0;\nvoid fragment() { float d = distance(UV, vec2(0.5)); float a = 1.0 - smoothstep(0.40, 0.42, d); a *= step(1.0 - (0.08 + fill * 0.84), UV.y); vec3 c = mix(vec3(0.55, 0.03, 0.03), vec3(0.25, 0.0, 0.0), d * 2.0); COLOR = vec4(c + vec3(0.25) * smoothstep(0.12, 0.0, distance(UV, vec2(0.36, 0.3))), a); }"
var life := 1.0:
	set(v):
		life = clampf(v, 0.0, 1.0)
		if _life_mat != null:
			_life_mat.set_shader_parameter("fill", life)
var _life_mat: ShaderMaterial = null
# The key prompts on the bar. Each slot's label (BAR_KEYS: the label's control, the key, the pad
# button) shows what the action is bound to. From the game's files: the picture of a mouse button
# (string list KeyNames: MOUSE1 = "{icon:lmb, 2.0}", a frame named by the GBID hash of "lmb") and of
# a pad button (atlas 2DUIFontIcons_XB1: frames "<button>_xb1", button1..4 = A B X Y, l1 r1 = LB RB,
# l2 r2 = LT RT). With a pad plugged in the pad's pictures show; the last device used wins (a key
# or mouse button brings the keys back).
# What each is bound to: controls.gd, the action named in BAR_KEYS.
# Ours: the pad pictures' size, their place (the label's; the game moves them under the slots), and the Xbox pictures for
# every pad.
const BAR_KEYS := [["SkillButton1_Text", "skill1"], ["SkillButton2_Text", "skill2"], ["SkillButton3_Text", "skill3"],
	["SkillButton4_Text", "skill4"], ["SkillButtonLeft_Text", "primary"], ["SkillButtonRight_Text", "strike"],
	["Potion_Text", "potion"], ["Evade_Text", "evade"]]
const KEY_NAMES := 4132
const PAD_SUFFIX := "_xb1"
const KEY_ICON_PX := 34.0
var pad_mode := false
var _key_labels := []   # [label, picture, action]
func _build_prompts(layout: Node) -> void:
	for e in BAR_KEYS:
		for l in layout.find_children(e[0], "Label", true, false):
			var pic := TextureRect.new()
			pic.name = "prompt"
			pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pic.size = Vector2(KEY_ICON_PX, KEY_ICON_PX)
			(l as Label).get_parent().add_child(pic)
			_key_labels.append([l, pic, e[1]])
	# for checks without a pad: -- --pad-prompts
	pad_mode = not Input.get_connected_joypads().is_empty() or "--pad-prompts" in OS.get_cmdline_user_args()
	Input.joy_connection_changed.connect(func(_id, on):
		pad_mode = on if on else not Input.get_connected_joypads().is_empty()
		_show_prompts())
	_show_prompts()


func _icon_named(n: String) -> Texture2D:
	return bar.image(UiDialog.name_hash(n)) if bar != null else null


var _prompts_of := -1       # the bindings shown (controls.gd changes)
func _show_prompts() -> void:
	_prompts_of = Controls.changes
	for e in _key_labels:
		var l := e[0] as Label
		var pic := e[1] as TextureRect
		if not is_instance_valid(l):
			continue
		var tex: Texture2D = null
		var text := ""
		if pad_mode:
			tex = _icon_named(Controls.pad_of(e[2]) + PAD_SUFFIX)
		var key := Controls.key_of(e[2])
		if key == "":
			key = Controls.key_of(e[2], true)
		if tex == null and key != "":
			# the key's shown name: "{icon:<frame>, <scale>}" or a plain text; an icon without a
			# frame (the KeyPrompt_ key caps are not pictures in the atlases read) shows the key
			var shown := String(Game.storage.text(KEY_NAMES, Controls.game_key(key)))
			if shown.begins_with("{icon:"):
				tex = _icon_named(shown.trim_prefix("{icon:").get_slice(",", 0).strip_edges().trim_suffix("}"))
				text = "" if tex != null else key.capitalize() if not key.contains("+") else key
			else:
				shown = GameText.plain(shown)
				text = shown if shown != "" else key
		l.text = text
		l.visible = tex == null
		pic.texture = tex
		pic.visible = tex != null
		pic.position = l.position + (l.size - pic.size) * 0.5


func _input(e: InputEvent) -> void:
	var pad := e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf((e as InputEventJoypadMotion).axis_value) > 0.5)
	var keys := (e is InputEventKey or e is InputEventMouseButton) and e.device != Controls.MADE_UP
	if (pad and not pad_mode) or (keys and pad_mode):
		pad_mode = pad
		_show_prompts()


var bar: UiDialog
var bar_root: Control
const MAP_METRES := 110.0                      # ours: metres across the minimap's map window
const OPEN_COLOR := Color(0.89, 0.85, 0.75)     # ours: the open way (the game's picture)
const CLOSED_COLOR := Color(0.55, 0.50, 0.42)   # ours: rock and cliffs
const EDGE_COLOR := Color(0.36, 0.31, 0.25)     # ours: the line between them
const MMAP_GROUP := 44                          # textures

const TRACKER_HIDDEN := ["emptyTracker_container", "dungeon_stackpanel", "localevent_stackpanel", "nearbyevent_stackpanel",
	"dungeon_invasion_stackpanel", "bounty_stackpanel", "progressupdate_stackpanel", "pvp_openworld_stackpanel",
	"pvp_vesselofhatred_stackpanel", "helltide_stackpanel", "Shared_Info_Stack", "Mastery_Stack", "event_progress_stack",
	"vertical_progress_bars", "player_indicator", "objectiveText_Optional", "objectiveText_Reward",
	"objectivePass", "objectiveFail", "SQ_Indent"]
const MINIMAP_HIDDEN := ["map_hotkey", "store_purchase_status_indicator", "devicebattery", "minimap_pvp_helltide_frame",
	"minimap_tutorial_anchor", "minimap_pve_arrow_region", "overlay_map_container", "Mini_Toast_Area",
	"ButcherTide_HorizontalStackPanel", "SSF_stack", "hardcoreSSF_stack", "hardcore_stack", "DifficultyName",
	"Difficulty_Icon", "Reminder_String", "priority_quest"]
const MINIMAP_SHOWN := ["MinimapStack", "Reminder_Content"]
# ours: ZoneTime's nBottom (1075) reads as its distance from the screen's bottom, not as a margin in
# the minimap's stack (as a margin it pushes the map 1 000 px down)
const MINIMAP_PATCH := {"ZoneTime": {"nBottom": 0}}

var view = null                 # the scene viewer: world, hero, camera
var ui = null                   # SwUi
var tracker: UiDialog
var tracker_root: Control
var minimap: UiDialog
var minimap_root: Control
var map_draw: Control = null
var quest_entry: Control = null
var _tiles := []                # [Texture2D, origin (x, y), size m]
var _mmaps := {}                # scene name -> texture SNO
# The map shows only what the hero has uncovered: round him, the game's reveal radius
# (GlobalUIData.flMinimapRevealRadius, the globals' record "ui"). Kept as a cover over the tiles:
# one pixel per FOG_M metres of the loaded scenes' square, clear where he has been.
# Ours: the cover's grain and its soft edge (FOG_EDGE m); the game's fade time is not played.
const GLOBALS_GROUP := 21
const FOG_M := 1.0
const FOG_EDGE := 4.0
var _reveal_r := 20.0           # used when the record gives none
var _fog: Image
# The tracked objective's place (the quest runner's `target`, the objective's marker in the game's
# records): a mark on the map, held at the map's edge when the place is farther than the window.
# Ours: the mark's drawing and colours (the game's own icon is not read yet).
var goal_from = null
const GOAL_COLOR := Color(0.95, 0.78, 0.25)
const SIDE_COLOR := Color(0.45, 0.68, 0.95)   # ours
var _fog_tex: ImageTexture
var _fog_rect := Rect2()        # the cover's square, world metres
var _fog_at := Vector2(INF, INF)
var _clock_t := 0.0


func setup(p_view) -> bool:
	add_to_group("hud")      # pad_windows.gd steps past it
	view = p_view
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var t0 := Time.get_ticks_msec()
	# the reader the loading screen's read-ahead made, its frames built (ui_dialog.gd read_ahead);
	# else a new one
	UiDialog.take_reader()
	ui = UiDialog.shared_reader(Game.storage)   # the one reader of the picture frames
	if ui == null:
		return false
	# what was read ahead and no screen asked for is let go once the late sheets are read
	# (loading_gone); the timer is for a start where the loading picture's end is never told
	get_tree().create_timer(300.0).timeout.connect(func():
		if not _later_asked:
			UiDialog.drop_ahead())
	var t1 := Time.get_ticks_msec()
	tracker = UiDialog.new(Game.storage, ui)
	tracker.linked = true      # (its lines' width, wrapping and font are their parent styles', objectiveEntry_contentText)
	for n in TRACKER_HIDDEN:
		tracker.hidden[n] = true
	tracker_root = tracker.build(TRACKER)
	UiDialog.prof_report("hud: tracker")
	add_child(tracker_root)
	var t2 := Time.get_ticks_msec()
	minimap = UiDialog.new(Game.storage, ui)
	for n in MINIMAP_HIDDEN:
		minimap.hidden[n] = true
	minimap.patch = MINIMAP_PATCH.duplicate(true)
	minimap_root = minimap.build(MINIMAP)
	UiDialog.prof_report("hud: minimap")
	# the screen's other branches (the big map's overlay, toasts, event trackers: Helltide, seasonal
	# events, PvP...) are the game's own to turn on during their events; at the start none is
	if minimap.main != null:
		for ch in minimap.main.get_children():
			if ch is Control and ch.has_meta("ui_style") and not String(ch.name) in MINIMAP_SHOWN:
				ch.visible = false
	add_child(minimap_root)
	var host = minimap.nodes.get("minimap_pve_main_world")
	if host is Control:
		# the map window is an instance of the Map dialog's map layer: its pins and event icons are
		# filled by the game at run time (none at the start); our drawing takes their place
		for ch in host.get_children():
			if ch is CanvasItem:
				ch.visible = false
		map_draw = Control.new()
		map_draw.name = "map_draw"
		map_draw.clip_contents = true
		map_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		map_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
		map_draw.draw.connect(func(): _map_list.draw_on(map_draw))
		host.add_child(map_draw)
	var t3 := Time.get_ticks_msec()
	bar = UiDialog.new(Game.storage, ui)
	bar.patch = ACTIONBAR_PATCH.duplicate(true)
	bar.templates_by_hash = true
	bar.root_only = [ACTIONBAR_LAYOUT]   # the other layouts are never shown: not built
	for n in ACTIONBAR_HIDDEN:
		bar.hidden[n] = true
	bar_root = bar.build(ACTIONBAR)
	UiDialog.prof_report("hud: action bar")
	var parts := [["the bar's build", Time.get_ticks_msec() - t3]]   # for the log: where the time after it goes
	var part_from := Time.get_ticks_msec()
	if bar.main != null:
		for part in bar.main.get_children():
			if not (part is Control) or not part.has_meta("ui_style"):
				continue
			if String(part.name) != ACTIONBAR_LAYOUT:
				part.visible = false
				continue
			for ch in part.get_children():
				if ch is Control and ch.has_meta("ui_style") and not String(ch.name) in ACTIONBAR_SHOWN:
					ch.visible = false
			_build_prompts(part)
	parts.append(["layouts hidden and the key prompts", Time.get_ticks_msec() - part_from])
	part_from = Time.get_ticks_msec()
	# after the layouts are chosen: only the shown one gets the liquid and the round cuts
	var round := Shader.new()
	round.code = ROUND_SHADER
	for n in bar_root.find_children("HealthBallBackground", "Control", true, false):
		if _shown_in(n, bar_root) and _life_mat == null:
			var disc := ColorRect.new()
			disc.name = "life_disc"
			disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			disc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var ls := Shader.new()
			ls.code = LIFE_SHADER
			_life_mat = ShaderMaterial.new()
			_life_mat.shader = ls
			_life_mat.set_shader_parameter("fill", life)
			disc.material = _life_mat
			n.add_child(disc)
	for n in bar_root.find_children("*", "Control", true, false):
		if String(n.name) in ROUND_PARTS and _shown_in(n, bar_root):
			for t in n.get_children():
				if t is TextureRect:
					var m := ShaderMaterial.new()
					m.shader = round
					(t as TextureRect).material = m
	parts.append(["shaders", Time.get_ticks_msec() - part_from])
	part_from = Time.get_ticks_msec()
	_build_resource()
	parts.append(["resource", Time.get_ticks_msec() - part_from])
	part_from = Time.get_ticks_msec()
	add_child(bar_root)
	globes = Globes.new()
	add_child(globes)
	globes.setup(self)
	world_draw = Control.new()
	world_draw.name = "world_draw"
	world_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world_draw.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world_draw.draw.connect(func(): _over_list.draw_on(world_draw))
	add_child(world_draw)
	move_child(world_draw, 0)   # under the tracker and the minimap
	var numbers := FightNumbers.new()      # over those struck
	numbers.hud = self
	add_child(numbers)
	move_child(numbers, 1)
	parts.append(["the bar added to the tree", Time.get_ticks_msec() - part_from])
	part_from = Time.get_ticks_msec()
	_read_tiles()
	parts.append(["map tiles", Time.get_ticks_msec() - part_from])
	part_from = Time.get_ticks_msec()
	resized.connect(_layout)
	_layout()
	parts.append(["layout", Time.get_ticks_msec() - part_from])
	var t4 := Time.get_ticks_msec()
	var part_texts: PackedStringArray = []
	for e in parts:
		part_texts.append("%s %d" % [e[0], int(e[1])])
	print("hud: action bar and the rest: %s (ms)" % ", ".join(part_texts))
	UiDialog.prof_report("hud: after the action bar's build")
	print("hud: built in %d ms (frames %d, tracker %d, minimap %d, action bar and the rest %d)" % [t4 - t0, t1 - t0, t2 - t1, t3 - t2, t4 - t3])
	return true


# Whether `n` and everything up to `top` is set visible (the dialog is not in the tree yet).
# The experience bar: the action bar's "ExperienceProgress", a UIProgressBarStyle, which the
# dialog builder does not draw. Its pictures are the style's own
# (tProgressBarBase.hOptionalUIProgressBarBaseFields: hProgressBackgroundImage,
# hProgressForegroundImage), found in the dialog's record by the control's name; the foreground is
# cut to the part of the level the hero has (hero.gd `experience` of stats.gd xp_to_next: the
# game's ExperienceTable.nDeltaXP). Ours: the foreground taken as the fill, cut from the left;
# hProgressFillLineImage (the bright line at the fill's end) and the smoothing (eSmoothing) are
# not drawn.
var _xp_clip: Control = null
var _xp_built := false
var experience := 0.0:
	set(v):
		experience = clampf(v, 0.0, 1.0)
		if _xp_clip != null and is_instance_valid(_xp_clip):
			_xp_clip.anchor_right = experience


static func _style_named(v, name: String):
	if v is Dictionary:
		if String(v.get("szName", "")) == name and v.get("ptInlineStyle") is Array:
			return v
		for x in v.values():
			var r = _style_named(x, name)
			if r != null:
				return r
	elif v is Array:
		for x in v:
			var r = _style_named(x, name)
			if r != null:
				return r
	return null


# Reads of the game's files for the bar go through the one worker (game.gd run): the storage
# is one for both threads. The worker is seldom idle while the world streams in (each job's end
# starts the next), so a job that was refused waits here and is started the moment the worker
# falls free (Game.busy_changed), ahead of the stream's next job, which then asks again.
var _worker_jobs: Array = []   # [work, done] waiting
func _on_worker(work: Callable, done: Callable) -> void:
	if Game.run(work, done):
		return
	_worker_jobs.append([work, done])
	if not Game.busy_changed.is_connected(_worker_free):
		Game.busy_changed.connect(_worker_free)


func _worker_free(is_busy: bool) -> void:
	if is_busy or _worker_jobs.is_empty() or not is_inside_tree():
		return
	var j: Array = _worker_jobs[0]
	if Game.run(j[0], j[1]):
		_worker_jobs.pop_front()


func _read_experience() -> Array:
	const NAME := "ExperienceProgress"
	var w = _style_named(JSON.parse_string(Game.storage.record_json(ACTIONBAR)), NAME)
	var f: Dictionary = {}
	if w is Dictionary and not (w.ptInlineStyle as Array).is_empty() and w.ptInlineStyle[0] is Dictionary:
		f = w.ptInlineStyle[0].get("tProgressBarBase", {}).get("hOptionalUIProgressBarBaseFields", {})
	var out := []
	for key in ["hProgressBackgroundImage", "hProgressForegroundImage"]:
		var h = f.get(key, {})
		out.append(bar.image(int(h.get("hImageHandle", 0))) if h is Dictionary and int(h.get("hImageHandle", 0)) != 0 else null)
	return out


func _build_experience(pictures: Array) -> void:
	const NAME := "ExperienceProgress"
	if bar_root == null or not is_instance_valid(bar_root):
		return
	var host: Control = null
	for n in bar_root.find_children(NAME, "Control", true, false):
		if _shown_in(n, bar_root):
			host = n
			break
	if host == null:
		return
	var back: Texture2D = pictures[0] if pictures.size() > 0 else null
	var fore: Texture2D = pictures[1] if pictures.size() > 1 else null
	if back != null:
		var b := TextureRect.new()
		b.texture = back
		b.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		b.stretch_mode = TextureRect.STRETCH_SCALE
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		host.add_child(b)
	_xp_clip = Control.new()
	_xp_clip.name = "experience_fill"
	_xp_clip.clip_contents = true
	_xp_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_xp_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_xp_clip.anchor_right = experience
	host.add_child(_xp_clip)
	var fill: Control
	if fore != null:
		var t := TextureRect.new()
		t.texture = fore
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_SCALE
		fill = t
	else:
		var cr := ColorRect.new()
		cr.color = Color(Rules.text("hud.experience_color", "d9a633"))   # ours: a plain bar when the record names no picture
		fill = cr
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_xp_clip.add_child(fill)
	# the fill keeps the whole bar's size while its window narrows
	var fit := func(): fill.size = host.size
	host.resized.connect(fit)
	fit.call()
	print("hud: experience bar, background %s, foreground %s" % [back != null, fore != null])


# The resource globe: a flat disc in "ResourceBackground", as the life globe's, filled to the
# hero's resource (hero.gd resource of resource_max). hud_globes.gd gives it the class's liquid (the class record's
# snoActorResourceGlobe). Ours: the disc, and hud.resource_color when no liquid is read.
const Globes = preload("res://viewer/hud_globes.gd")
var globes: Control = null
var _resource_mat: ShaderMaterial = null
func _build_resource() -> void:
	for n in bar_root.find_children("ResourceBackground", "Control", true, false):
		if _shown_in(n, bar_root) and _resource_mat == null:
			var disc := ColorRect.new()
			disc.name = "resource_disc"
			disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			disc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var col := Color(Rules.text("hud.resource_color", "2a4fb0"))
			var sh := Shader.new()
			sh.code = LIFE_SHADER.replace("vec3(0.55, 0.03, 0.03)", "vec3(%f, %f, %f)" % [col.r, col.g, col.b]).replace("vec3(0.25, 0.0, 0.0)", "vec3(%f, %f, %f)" % [col.r * 0.4, col.g * 0.4, col.b * 0.4])
			_resource_mat = ShaderMaterial.new()
			_resource_mat.shader = sh
			_resource_mat.set_shader_parameter("fill", 0.0)
			disc.material = _resource_mat
			n.add_child(disc)


# The skills' pictures on the bar: each power's own icon (PowerDefinition.hIconNormal, an image
# handle; stats.gd power_use "icon") in the bar's slot buttons, "SkillButton1".."SkillButton4"
# for the hero's bar slots (hero.gd skills) and "SkillButtonLeft" for the basic attack. A slot
# that cannot be used now (hero.skill_block: level, cooldown, resource) is dimmed.
# Ours: which slot shows what (the game's bar is the player's own arrangement), the dimming
# (hud.skill_dim), and the picture laid over the whole button.
const SKILL_SLOTS := ["SkillButton1", "SkillButton2", "SkillButton3", "SkillButton4"]
var _skill_dimmed := {}    # slot -> the last skill_block answer shown
var _skill_icons := {}     # slot (-1: the basic attack) -> TextureRect
var _skill_icons_off := {}      # slot -> [its picture, the record's for when it cannot be used (null: none)]
var _skills_shown = null   # the hero's skills the icons were made for
func _skill_icon(button: String, tex: Texture2D) -> TextureRect:
	if tex == null:
		# an emptied slot: the picture it had goes
		for n in bar_root.find_children(button, "Control", true, false):
			var was = n.get_node_or_null("skill_icon")
			if was != null:
				was.free()
		return null
	for n in bar_root.find_children(button, "Control", true, false):
		if _shown_in(n, bar_root):
			var old = n.get_node_or_null("skill_icon")
			if old != null:
				old.free()
			var t := TextureRect.new()
			t.name = "skill_icon"
			t.texture = tex
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			t.mouse_filter = Control.MOUSE_FILTER_IGNORE
			t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			n.add_child(t)   # over the button's own (empty slot) picture
			# the key's label stays over the picture
			for lab in n.find_children(button + "_Text", "Control", true, false):
				lab.get_parent().move_child(lab, -1)
				(lab as Control).z_index = 1
			_left_label(t)
			return t
	return null


# Ours: the seconds left of a cooldown, over the dimmed picture.
func _left_label(over: Control) -> Label:
	var left := Label.new()
	left.name = "cooldown_left"
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	left.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	left.add_theme_font_size_override("font_size", 18)
	left.add_theme_color_override("font_outline_color", Color.BLACK)
	left.add_theme_constant_override("outline_size", 4)
	over.add_child(left)
	return left


# The evade's button (hero.gd): the bar's dialog has its picture (the control Evade_Icon); it is dimmed, with the seconds
# left over the button, as a skill's.
var _evade_bar := 0          # the bar (its instance id) these are of
var _evade_icon = null
var _evade_left = null
func _evade_tick(hero) -> void:
	if not ("evade_use" in hero) or (hero.evade_use as Dictionary).is_empty():
		return
	if _evade_bar != bar_root.get_instance_id():
		_evade_bar = bar_root.get_instance_id()
		_evade_icon = null
		for n in bar_root.find_children("Evade_Icon", "Control", true, false):
			if _shown_in(n, bar_root) and n.get_parent() is Control:
				_evade_icon = n
				_evade_left = _left_label(n.get_parent())
				break
		print("hud: the evade's picture on the bar: %s" % (_evade_icon != null))
	if _evade_icon == null or not is_instance_valid(_evade_icon):
		return
	var dim := Rules.num("hud.skill_dim", 0.35)
	var off: bool = hero.evade_block() == "cooldown"
	(_evade_icon as Control).modulate = Color(dim, dim, dim) if off else Color.WHITE
	(_evade_left as Label).text = str(int(ceil(hero.evade_wait))) if off and hero.evade_wait > 0.0 else ""


func _skills_tick(hero) -> void:
	if bar_root == null or not ("skills" in hero):
		return
	_evade_tick(hero)
	if not (_skills_shown is Array) or _skills_shown != hero.skills:
		# the pictures are read from the game's files on the worker (_on_worker)
		_skills_shown = (hero.skills as Array).duplicate()
		_skill_icons.clear()
		var handles := [int(hero.basic_attack.get("icon", 0)) if "basic_attack" in hero else 0]
		for i in mini(SKILL_SLOTS.size(), hero.skills.size()):
			handles.append(int(hero.skills[i].get("icon", 0)))
		var off_handles := [0] + (hero.skills as Array).slice(0, handles.size() - 1).map(func(s): return int(s.get("icon_off", 0)))
		var two := {}
		_on_worker(func():
			var out := []
			for h in handles:
				out.append(bar.image(int(h)) if int(h) != 0 else null)
			for i in range(1, handles.size()):
				two[i - 1] = [out[i], bar.image(int(off_handles[i])) if int(off_handles[i]) != 0 and off_handles[i] != handles[i] else null]
			return out,
			func(texs):
				if bar_root == null or not is_instance_valid(bar_root) or not (texs is Array):
					return
				_skill_icons_off = two
				var shown := 0
				for i in range(1, (texs as Array).size()):
					var t := _skill_icon(SKILL_SLOTS[i - 1], texs[i])
					if t != null:
						_skill_icons[i - 1] = t
						shown += 1
				var b := _skill_icon("SkillButtonLeft", texs[0])
				if b != null:
					_skill_icons[-1] = b
				print("hud: %d of %d skill icons on the bar, basic attack %s" % [shown, handles.size() - 1, b != null]))
	var dim := Rules.num("hud.skill_dim", 0.35)
	for i in _skill_icons:
		if i >= 0 and is_instance_valid(_skill_icons[i]):
			var why: String = hero.skill_block(i)
			var t := _skill_icons[i] as TextureRect
			var off := why in ["level", "town", "weapon", "cooldown", "resource", "target"]
			# the record's own picture of a skill that cannot be used (PowerDefinition.hIconInactive); OURS, for one without: dimmed
			var two: Array = _skill_icons_off.get(i, [null, null])
			var other: bool = two[0] != null and two[1] != null and Rules.flag("hud.skill_inactive_icon", true)
			if other and t.texture != two[1 if off else 0]:
				t.texture = two[1 if off else 0]
			# self_modulate: the picture alone is dimmed, the seconds over it stay bright
			t.self_modulate = Color(dim, dim, dim) if off and not other else Color.WHITE
			var left = t.get_node_or_null("cooldown_left")
			if left is Label:
				var s := float(hero.skill_waits.get(i, 0.0)) if "skill_waits" in hero else 0.0
				(left as Label).text = str(int(ceil(s))) if s > 0.0 else ""
			if _skill_dimmed.get(i, false) != off:
				_skill_dimmed[i] = off
				print("hud: bar slot %d %s" % [i, ("dimmed (%s)" % why) if off else "bright"])


func _shown_in(n: Node, top: Node) -> bool:
	while n != null and n != top:
		if n is CanvasItem and not (n as CanvasItem).visible:
			return false
		n = n.get_parent()
	return true


func _layout() -> void:
	var k := size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0
	for pair in [[tracker, tracker_root], [minimap, minimap_root], [bar, bar_root]]:
		if pair[1] == null:
			continue
		(pair[1] as Control).scale = Vector2(k, k)
		(pair[0] as UiDialog).relayout(pair[1], Vector2(size.x / k, UiDialog.DESIGN.y))
	if map_draw != null:
		map_draw.size = (map_draw.get_parent() as Control).size
		map_draw.position = Vector2.ZERO
	_show_prompts()


# The tracked quest: its name and the current objective (empty: none).
func set_quest(title: String, objective: String) -> void:
	if tracker == null:
		return
	var stack = tracker.nodes.get("quest_stackpanel")
	if not (stack is Control):
		return
	# A new phase changes the texts only: the entry made from the template stays, and only the
	# tracker is laid out again (making the entry anew and laying out the map and the action bar
	# with it held a frame for 0.5 to 1.9 s at every phase).
	var ts := Time.get_ticks_usec()
	var had_objective := quest_entry != null and is_instance_valid(quest_entry) and quest_entry.find_child("objective_0", true, false) != null
	if quest_entry != null and (title == "" or had_objective != (objective != "")):
		quest_entry.queue_free()
		quest_entry = null
	if title == "":
		_layout_tracker()
		return
	if quest_entry == null:
		quest_entry = tracker.instance_template("quest_template", "quest_entry")
		if quest_entry == null:
			return
		stack.add_child(quest_entry)
		var lines = quest_entry.find_child("event_entries_stack", true, false)
		if lines is Control and objective != "":
			var o := tracker.instance_template("objective_template", "objective_0")
			if o != null:
				lines.add_child(o)
				QuestBars.show(o, {})
	ts = Game.slow("hud: the quest's entry made", ts)
	var nm = quest_entry.find_child("event_name", true, false)
	if nm is Label:
		nm.text = GameText.plain(title)
	var tx = quest_entry.find_child("objectiveText", true, false)
	if tx is Label:
		tx.text = GameText.plain(objective)
	_layout_tracker()
	Game.slow("hud: the tracker laid out", ts)


func _layout_tracker() -> void:
	if tracker_root == null:
		return
	var k := size.y / UiDialog.DESIGN.y if size.y > 0 else 1.0
	(tracker_root as Control).scale = Vector2(k, k)
	tracker_root.position.x = 0.0
	tracker.relayout(tracker_root, Vector2(size.x / k, UiDialog.DESIGN.y))
	# OURS: moved left by what the objective's line stands out of the screen (its entry is 40 wider than the box that holds it;
	# how bEncloseChildren and the negative nRight make room for that in the game is not known)
	var line = quest_entry.find_child("objectiveText", true, false) if quest_entry != null and is_instance_valid(quest_entry) else null
	if line is Control and size.x > 0:
		tracker_root.position.x = minf(0.0, get_global_rect().end.x - (line as Control).get_global_rect().end.x)


# The area's name at the top of the minimap.
func set_area(name: String, color := Color.WHITE) -> void:
	var l = minimap.nodes.get("area_name") if minimap != null else null
	if l is Label:
		if l.text == name:
			return
		l.text = name
		l.self_modulate = color      # LevelAreaDefinition.rgbaMapTextColor
		# the name's own window alone is laid out again (all three were: 0.14 s of the start)
		if minimap_root != null and size.y > 0:
			minimap.relayout(minimap_root, Vector2(size.x / (size.y / UiDialog.DESIGN.y), UiDialog.DESIGN.y))
		else:
			_layout()


# Over the world: the phase's mark above each place it points at (quest_runner.gd `indicators`), and
# the name and prompt of the actor the hero can use now (ambient.gd `focus`: a person the quest
# waits for, a closed door), from the game's texts: the actor's Name (string list Actor_<name>) and
# InteractOptions "Interact".
# Ours: the drawing (a diamond PIN_RISE m over the place, text NAME_RISE m over the actor's feet),
# its font and colours; the game's own nameplate dialog and pin icon are not read yet.
# The quest's marks are the game's: GlobalUIData.arPrioritySideQuestIcons holds, per kind of quest,
# the map icons (hIconAvailable / hIconTracked / hIconUntracked) and the effects shown over a
# person or place (snoParticleOverheadQuest...). The tracked quest's objective takes hIconTracked on
# the minimap and snoParticleOverheadQuestProgressTracked over the place.
# A side quest takes the entry of its ePrioritySideQuestType (quest_offers.gd); entry QUEST_ICONS_MAIN is the campaign's by its
# effects' names (NPC_MainQuest...). A side quest without priority has no entry: its effects are found by their names beside the
# others' (NPC_SideQuest...), its map icon is not found yet. Ours: the diamond in its place.
# Ours too: the icon's size on the minimap and the effect's height over the marker.
const QUEST_ICONS_MAIN := 4
const QUEST_ICON_PX := 26.0
const PLAIN_SIDE := -1
const PLAIN_EFFECTS := {"snoParticleOverheadQuestAvailable": "NPC_SideQuestAvailable", "snoParticleOverheadQuestProgressTracked": "NPC_SideQuestProgress_Tracked",
	"snoParticleOverheadQuestProgressUntracked": "NPC_SideQuestProgress_Untracked"}
const PARTICLES := 27
var side_play = null     # side_play.gd (the prologue sets it)
var _quest_entries := {}      # kind -> its entry, {} for none
var _quest_tex := {}          # hIcon -> Texture2D, null while it is read, false for none
var _over := {}   # place -> the effect's holder
var _offer_over := {}         # [quest, place] -> the effect's holder
func _quest_entry(kind := QUEST_ICONS_MAIN) -> Dictionary:
	if not _quest_entries.has(kind):
		var got := {}
		if kind == PLAIN_SIDE:
			for e in Game.storage.toc_entries(PARTICLES):
				for k in PLAIN_EFFECTS:
					if String(e.name) == PLAIN_EFFECTS[k]:
						got[k] = {"sno": int(e.id), "name": String(e.name)}
		else:
			var arr = _ui_globals().get("arPrioritySideQuestIcons", [])
			if arr is Array and kind >= 0 and arr.size() > kind and arr[kind] is Dictionary:
				got = arr[kind]
		_quest_entries[kind] = got      # (set whole: the worker may ask, _quest_icon)
	return _quest_entries[kind]


# The kind of the quest in play.
func _quest_kind() -> int:
	return int(side_play.kind_in_play()) if side_play != null and is_instance_valid(side_play) else QUEST_ICONS_MAIN


# The interface's globals (GlobalUIData: the record named "ui" among the globals), read once.
var _globals = null
func _ui_globals() -> Dictionary:
	if _globals == null:
		var got := {}
		for e in Game.storage.toc_entries(GLOBALS_GROUP):
			if String(e.name) == "ui":
				var j = JSON.parse_string(Game.storage.record_json(int(e.id)))
				if j is Dictionary and j.get("ptContent") is Array and (j.ptContent as Array).size() > 0:
					got = j.ptContent[0]
		_globals = got
	return _globals


# Read on the worker, once each; null until then (_quest_tex null) and when there is none (false). Read as the marks
# were first drawn, it held the picture for the worker's job, up to 0.27 s.
func _quest_icon(field := "hIconTracked", kind := -2) -> Texture2D:
	if kind == -2:
		kind = _quest_kind()
	var key := "%d:%s" % [kind, field]
	if not _quest_tex.has(key) and minimap != null:
		_quest_tex[key] = null
		_on_worker(func():
			var h := int(_quest_entry(kind).get(field, 0))
			return minimap.image(h) if h != 0 else null, func(t):
			_quest_tex[key] = t if t != null else false)
	return _quest_tex[key] if _quest_tex.get(key) is Texture2D else null


func _icon_read(field := "hIconTracked", kind := -2) -> bool:
	return _quest_tex.get("%d:%s" % [_quest_kind() if kind == -2 else kind, field]) != null


# The effect over each who offers a quest now (side_play.gd places).
func _offer_marks() -> void:
	var now := {}
	if side_play != null and is_instance_valid(side_play) and view != null and view.has_method("spawn_particle") and view.get("world") != null:
		for m in side_play.places():
			now[[int(m.quest), (m.at as Vector3).snapped(Vector3.ONE * 0.5)]] = m
	for k in _offer_over.keys():
		if not now.has(k) or not is_instance_valid(_offer_over[k]):
			if is_instance_valid(_offer_over[k]):
				_offer_over[k].queue_free()
			_offer_over.erase(k)
	for k in now:
		if _offer_over.has(k):
			continue
		_quest_icon("hIconAvailable", int(now[k].prio))
		if not _icon_read("hIconAvailable", int(now[k].prio)):
			continue      # the entry is being read on the worker
		var fx = _quest_entry(int(now[k].prio)).get("snoParticleOverheadQuestAvailable")
		if not (fx is Dictionary) or int(fx.get("sno", -1)) <= 0:
			continue
		var holder := Node3D.new()
		holder.name = "offer_mark"
		(view.world as Node3D).add_child(holder)
		view.spawn_particle(int(fx.sno), (now[k].at as Vector3) + Vector3(0, 0, PIN_RISE), holder)
		_offer_over[k] = holder


# The effect over each place the phase points at, made when the place appears and freed with it.
func _overhead_marks() -> void:
	var places: Array = goal_from.indicators if goal_from != null and is_instance_valid(goal_from) else []
	# a place that moved a little is the same mark going with its person (a led phase): the
	# effect goes along instead of being made anew
	for k in _over.keys():
		if k in places:
			continue
		var moved := false
		for p: Vector3 in places:
			if not _over.has(p) and p.distance_to(k) < 1.0 and is_instance_valid(_over[k]):
				(_over[k] as Node3D).position += p - (k as Vector3)
				_over[p] = _over[k]
				moved = true
				break
		if not moved and is_instance_valid(_over[k]):
			_over[k].queue_free()
		_over.erase(k)
	if minimap != null and not _icon_read():
		_quest_icon()
		return   # the entry is being read on the worker
	var fx = _quest_entry(_quest_kind()).get("snoParticleOverheadQuestProgressTracked")
	var sno := int(fx.get("sno", -1)) if fx is Dictionary else -1
	if sno <= 0 or view == null or not view.has_method("spawn_particle") or view.get("world") == null:
		return
	for p: Vector3 in places:
		if not _over.has(p):
			var holder := Node3D.new()
			holder.name = "quest_mark"
			(view.world as Node3D).add_child(holder)
			view.spawn_particle(sno, p + Vector3(0, 0, PIN_RISE), holder)
			_over[p] = holder
			print("hud: quest mark effect %d over %s, %d nodes" % [sno, p, holder.get_child_count()])


const INTERACT_TEXTS := 557647
const PIN_RISE := 3.1
const NAME_RISE := 2.3
var world_draw: Control
func _to_screen(p: Vector3):
	var cam = view.camera
	if cam == null or view.world == null or not (cam is Camera3D):
		return null
	var w: Vector3 = (view.world as Node3D).global_transform * p
	if (cam as Camera3D).is_position_behind(w):
		return null
	return (cam as Camera3D).unproject_position(w)


const DrawList = preload("res://viewer/draw_list.gd")
const FightNumbers = preload("res://viewer/fight_numbers.gd")
const Stagger = preload("res://viewer/stagger.gd")
const UiSound = preload("res://viewer/ui_sound.gd")
const OwnBars = preload("res://viewer/own_bars.gd")
var servant_bars := []      # own_bars.gd read_servant: over those he called
var own_bars := []          # own_bars.gd read, for the hero's class (hud_globes.gd)
var _over_list := DrawList.new()
var _map_list := DrawList.new()
# After all the nodes' work of the frame (put off by _process): where the hero, the camera and the people stand
# then is where the marks are drawn. Only what is another than before is drawn anew.
func _gather() -> void:
	if world_draw != null and world_draw.is_visible_in_tree():
		var t0 := Time.get_ticks_usec()
		_over_list.begin()
		_draw_over_world()
		if _over_list.changed():
			world_draw.queue_redraw()
		Game.part("the marks over the world drawn", t0)
	if map_draw != null and map_draw.is_visible_in_tree():
		_draw_map()


func _draw_over_world() -> void:
	if view == null or view.hero == null or not visible:
		return
	for gt: Vector3 in (goal_from.indicators if goal_from != null and is_instance_valid(goal_from) else []):
		var s = _to_screen(gt + Vector3(0, 0, PIN_RISE))
		if s == null or (_over.has(gt) and is_instance_valid(_over[gt]) and _over[gt].get_child_count() > 0):
			continue   # the game's effect stands there
		var c: Vector2 = s
		# the effect's kind is not drawn yet (its emitter comes back empty): the same quest's map
		# icon stands in its place
		var qi := _quest_icon()
		if qi != null:
			var qs := Vector2(QUEST_ICON_PX, QUEST_ICON_PX) * 1.6
			_over_list.draw_texture_rect(qi, Rect2(c - qs * 0.5, qs), false)
			continue
		if _quest_tex == null:
			continue   # still read
		var d := 9.0
		var dia := PackedVector2Array([c + Vector2(0, -d * 1.4), c + Vector2(d, 0), c + Vector2(0, d * 1.4), c + Vector2(-d, 0)])
		_over_list.draw_colored_polygon(dia, GOAL_COLOR)
		dia.append(dia[0])
		_over_list.draw_polyline(dia, Color(0.1, 0.08, 0.06), 2.0)
	var hero = view.hero
	_draw_target()
	_draw_holding(hero)
	if view.get("combat") != null:
		var up := size.y / UiDialog.DESIGN.y
		_draw_states(view.combat.on_hero, Vector2(size.x * 0.5, size.y - Rules.num("hud.hero_states_up", 190.0) * up), up)
		_draw_gains(view.combat.guard, Vector2(size.x * 0.5, size.y - Rules.num("hud.gains_up", 240.0) * up), up)
	_draw_own_bars(hero)
	_draw_servants()
	_draw_talk_marks(hero)
	if hero.get("ambient") == null or not hero.ambient.has_method("focus"):
		return
	var a: Dictionary = hero.ambient.focus(hero.position, hero.talk_spots)
	if a.is_empty():
		return
	var at = _to_screen((a.node as Node3D).position + Vector3(0, 0, NAME_RISE))
	if at == null:
		return
	var font := get_theme_default_font()
	# The storage is not for two threads: the two texts are read once and kept, and only while the
	# worker is idle (a frame drawn while it reads shows the name a frame later).
	var key := int(a.actor)
	if not _focus_names.has(key) or _focus_prompt == "":
		if Game.busy:
			return
		_focus_names[key] = Game.shown_text(String(Game.storage.text(key, "Name")))
		_focus_prompt = GameText.plain(String(Game.storage.text(INTERACT_TEXTS, "Interact")))
	var name: String = _focus_names[key]
	var prompt := _focus_prompt
	var y := 0.0
	for line in [[name, 18, Color(0.95, 0.92, 0.85)], [prompt, 15, Color(0.75, 0.85, 0.6)]]:
		if String(line[0]) == "":
			continue
		var w := font.get_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1]).x
		var pos := Vector2((at as Vector2).x - w * 0.5, (at as Vector2).y + y)
		_over_list.draw_string_outline(font, pos, line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1], 4, Color(0, 0, 0, 0.85))
		_over_list.draw_string(font, pos, line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1], line[2])
		y += line[1] + 4.0


# He holds his hand to a thing: how much of it is done, and the word of its record. OURS: the bar's look and its place.
func _draw_holding(hero) -> void:
	var h: Dictionary = hero.get("holding") if hero != null and hero.get("holding") is Dictionary else {}
	if h.is_empty() or not bool(h.bar):
		return
	var up := size.y / UiDialog.DESIGN.y
	var box := Vector2(Rules.num("hud.holding_wide", 200.0), Rules.num("hud.holding_high", 7.0)) * up
	var r := Rect2(Vector2((size.x - box.x) * 0.5, size.y - Rules.num("hud.holding_up", 300.0) * up), box)
	_over_list.draw_rect(r.grow(2.0), Color(0, 0, 0, 0.75))
	_over_list.draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(1.0 - float(h.left) / maxf(float(h.of), 0.01), 0.0, 1.0), r.size.y)), Color(0.85, 0.72, 0.42))
	var font := get_theme_default_font()
	var px := int(16 * up)
	var w := font.get_string_size(String(h.text), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := Vector2((size.x - w) * 0.5, r.position.y - 8.0 * up)
	_over_list.draw_string_outline(font, at, h.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(0, 0, 0, 0.85))
	_over_list.draw_string(font, at, h.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(0.95, 0.92, 0.85))


var _focus_names := {}     # actor sno -> the name shown over the one in focus
var _focus_prompt := ""    # the "Interact" line


# The target's bar: the name and life of the monster hit last, at the top's middle for TARGET_STAYS s.
# Ours: its look and place (the game's own target frame dialog is not built yet).
const TARGET_STAYS := 4.0
# A person with talks of their own (talks.gd) carries a mark over the head; the game's is a small
# light plate with three dots. Ours: the plate is drawn here, not the game's picture, and its
# height and the distance it shows from.
# Rules "hud.talk_mark_rise", "hud.talk_mark_far", "hud.talk_map_mark", "hud.talk_map_gap".
var TALK_MARK_RISE: float:
	get: return preload("res://viewer/rules.gd").num("hud.talk_mark_rise", 2.3)
var TALK_MARK_FAR: float:
	get: return preload("res://viewer/rules.gd").num("hud.talk_mark_far", 30.0)
func _draw_talk_marks(hero) -> void:
	if hero.get("ambient") == null or not hero.ambient.has_method("has_talks"):
		return
	var far := TALK_MARK_FAR
	for a in hero.ambient.speakers_near(hero.position, far):
		if not is_instance_valid(a.node) or not (a.node as Node3D).visible:
			continue
		var p: Vector3 = (a.node as Node3D).position
		if p.distance_to(hero.position) > far:
			continue
		# a person of service carries its service's mark instead (_service_icon)
		var mark := _service_icon(a)
		if mark == null and not hero.ambient.has_talks(a):
			continue
		var at = _to_screen(p + Vector3(0, 0, TALK_MARK_RISE))
		if at == null:
			continue
		if mark != null:
			var mark_px: float = preload("res://viewer/rules.gd").num("hud.service_mark_px", 40.0)
			var ms := Vector2(mark_px, mark_px)
			# above the place of the name and the prompt of a pointed person (_draw_world writes them
			# from the same height down), which covered the mark
			_over_list.draw_texture_rect(mark, Rect2((at as Vector2) - Vector2(ms.x * 0.5, ms.y + preload("res://viewer/rules.gd").num("hud.service_mark_gap", 22.0)), ms), false)
			continue
		var r := Rect2((at as Vector2) - Vector2(13, 9), Vector2(26, 15))
		_over_list.draw_rect(r, Color(0.93, 0.92, 0.88))
		_over_list.draw_rect(r, Color(0.1, 0.1, 0.1), false, 1.5)
		for i in 3:
			_over_list.draw_circle(r.position + Vector2(7 + 6 * i, 7.5), 1.6, Color(0.15, 0.15, 0.15))


# The mark of an actor that offers a service (vendors.gd mark(): ActorServiceDefinition.hIconImage,
# hLockedIconImage while one of its arLockConditions does not hold, none while snoVisibleCondition
# does not hold), or null. HYPOTHESIS: the same picture stands over the head and on the minimap
# (the Stash carries it in its own ptUIData.hMinimapIcon; persons have 0 there).
# Ours: the sizes on screen.
# rules "hud.service_mark_px" (40), "hud.service_mark_gap" (22: the mark's foot over the name's
# line), "hud.service_map_px" (24)
var vendors = null       # vendors.gd (the prologue sets it)
var _service_icons := {}
var _service_marks := {}          # actor -> [when (ms), vendors.gd mark()]
func _service_icon(a: Dictionary) -> Texture2D:
	if vendors == null or minimap == null or a.get("dead", false):
		return null
	var actor := int(a.get("actor", -1))
	# an actor not asked about yet is read from the records: not beside a job of the worker
	# (the mark then comes a frame later)
	# (known is asked first: Game.busy counts as asking for the worker, and this runs every frame)
	if not vendors.knows(actor) and Game.busy:
		return null
	if vendors.category(actor) == "":
		return null
	# (its conditions are asked of the storage: a few times a second, not for each of a town's in each frame)
	var now := Time.get_ticks_msec()
	if not _service_marks.has(actor) or now - int(_service_marks[actor][0]) >= Rules.num("hud.service_each", 0.25) * 1000.0:
		_service_marks[actor] = [now, vendors.mark(actor)]
	var m: Dictionary = _service_marks[actor][1]
	if not bool(m.get("visible", true)):
		return null
	var h := int(m.get("locked_icon", 0)) if bool(m.get("locked", false)) and int(m.get("locked_icon", 0)) != 0 else int(m.get("icon", 0))
	if not _service_icons.has(h):
		var t: Texture2D = minimap.image(h)
		_service_icons[h] = t if t != null else false
	return _service_icons[h] if _service_icons[h] is Texture2D else null


# The life of those he called, over whom the game shows it (PetTypes.bHasMinionHealthBar: summons.gd with_bars).
# OURS: over one who is whole too (hud.servant_bars_whole), how high over his feet (hud.own_bars_up, as the hero's own).
func _draw_servants() -> void:
	if servant_bars.is_empty() or minimap == null or view.get("combat") == null or not Rules.flag("hud.servant_bars", true):
		return
	for p in view.combat.summons.with_bars():
		if p.life >= 1.0 and not Rules.flag("hud.servant_bars_whole", true):
			continue
		var at = _to_screen((p.a.node as Node3D).position + Vector3(0, 0, Rules.num("hud.own_bars_up", 2.3)))
		if at != null:
			OwnBars.draw(_over_list, servant_bars, {"life": p.life}, at, size.y / UiDialog.DESIGN.y, _stagger_picture)


# The bars over his own head (own_bars.gd).
func _draw_own_bars(hero) -> void:
	if own_bars.is_empty() or minimap == null or not ("resource_max" in hero) or not (hero as Node3D).visible or ("down" in hero and hero.down):
		return
	var parts := {}
	if Rules.flag("hud.own_life", false) and float(hero.life_max) > 0.0:
		parts["life"] = float(hero.life) / float(hero.life_max)
	if Rules.flag("hud.own_resource", true) and float(hero.resource_max) > 0.0:
		parts["resource"] = float(hero.resource) / float(hero.resource_max)
		var second: Dictionary = hero.second_resource() if hero.has_method("second_resource") else {}
		if not second.is_empty():
			parts["second"] = float(second.now) / maxf(1.0, float(second.most))
	var at = _to_screen((hero as Node3D).position + Vector3(0, 0, Rules.num("hud.own_bars_up", 2.3))) if not parts.is_empty() else null
	if at != null:
		OwnBars.draw(_over_list, own_bars, parts, at, size.y / UiDialog.DESIGN.y, _stagger_picture)


var target_low := 0.0        # where the target's bar and its states end on the screen, 0 while none is shown (ui_tutorial.gd)
func _draw_target() -> void:
	target_low = 0.0
	var amb = view.hero.get("ambient")
	if amb == null or not ("last_hit" in amb) or (amb.last_hit as Dictionary).is_empty():
		return
	if Time.get_ticks_msec() / 1000.0 - float(amb.last_hit_at) > TARGET_STAYS:
		return
	var a: Dictionary = amb.last_hit
	var k := size.y / UiDialog.DESIGN.y
	var w := 420.0 * k
	var h := 14.0 * k
	var at := Vector2((size.x - w) * 0.5, 96.0 * k)
	var font := get_theme_default_font()
	var tk := int(a.actor)
	if not _focus_names.has(tk):
		if Game.busy:
			return
		_focus_names[tk] = Game.shown_text(String(Game.storage.text(tk, "Name")))
	var nm: String = _focus_names[tk]
	var fs := maxi(12, int(26.0 * k))
	var tw := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_over_list.draw_string_outline(font, Vector2((size.x - tw) * 0.5, at.y - 8.0 * k), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85))
	_over_list.draw_string(font, Vector2((size.x - tw) * 0.5, at.y - 8.0 * k), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.95, 0.92, 0.85))
	_over_list.draw_rect(Rect2(at - Vector2(2, 2), Vector2(w + 4, h + 4)), Color(0, 0, 0, 0.8))
	var part := clampf(float(a.life) / maxf(1.0, float(a.life_max)), 0.0, 1.0)
	_over_list.draw_rect(Rect2(at, Vector2(w * part, h)), Color(0.62, 0.06, 0.05))
	_draw_owed(a, at, w * part, w, h)
	var under := _draw_stagger(a, at + Vector2(w * 0.5, h + 2.0), w)
	under += _draw_traits(a, at + Vector2(w * 0.5, h + under + 4.0 * k), k)
	_draw_states(a, at + Vector2(w * 0.5, h + under + 22.0 * k), k)
	target_low = at.y + h + under + 30.0 * k


# The special traits of a champion or an elite (monster_traits.gd) under its life: each one's picture (MonsterAffixDefinition.hIcon) and
# name, in rows no wider than hud.traits_wide times the bar. OURS: the place, the sizes. Gives the height taken.
func _draw_traits(a: Dictionary, top: Vector2, k: float) -> float:
	var shown: Array = (a.get("traits", []) as Array).filter(func(t): return t.shown and String(t.label) != "")
	if shown.is_empty() or minimap == null or not Rules.flag("hud.traits", true):
		return 0.0
	var font := get_theme_default_font()
	var fs := maxi(10, int(18.0 * k))
	var px := Rules.num("hud.traits_px", 26.0) * k
	var gap := 12.0 * k
	var rows := [[]]
	var long := 0.0
	for t in shown:
		var label := Game.shown_text(String(t.label))
		var wide := px + 4.0 * k + font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if not (rows[-1] as Array).is_empty() and long + gap + wide > 420.0 * k * Rules.num("hud.traits_wide", 1.6):
			rows.append([])
			long = 0.0
		long += wide + (gap if long > 0.0 else 0.0)
		rows[-1].append([t, label, wide])
	var y := top.y
	for row in rows:
		var all := gap * ((row as Array).size() - 1)
		for e in row:
			all += float(e[2])
		var x := top.x - all * 0.5
		for e in row:
			var pic = _stagger_picture(int(e[0].icon))
			if pic is Texture2D:
				_over_list.draw_texture_rect(pic, Rect2(x, y, px, px), false)
			var foot := Vector2(x + px + 4.0 * k, y + px * 0.5 + fs * 0.35)
			_over_list.draw_string_outline(font, foot, e[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85))
			_over_list.draw_string(font, foot, e[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.85, 0.62))
			x += float(e[2]) + gap
		y += px + 3.0 * k
	return y - top.y


# The game's own picture over the part of the life that the damage over time will still take (state_looks.gd bar_picture).
var _owed_picture = null
func _draw_owed(a: Dictionary, at: Vector2, full: float, w: float, h: float) -> void:
	var fight = view.get("combat")
	if fight == null or not a.has("states") or minimap == null or int(fight.looks.bar_picture) <= 0:
		return
	if _owed_picture == null:
		if Game.busy:
			return
		_owed_picture = minimap.image(int(fight.looks.bar_picture))
		if _owed_picture == null:
			_owed_picture = false
	var owed := minf(full, w * float(fight.looks.owed(a)) / maxf(1.0, float(a.life_max)))
	if _owed_picture is Texture2D and owed >= 1.0:
		_over_list.draw_texture_rect(_owed_picture, Rect2(at + Vector2(full - owed, 0.0), Vector2(owed, h)), false)


# The bar of a boss's stagger under his life (stagger.gd bar): two halves that grow from the middle, the sign between them;
# while he is staggered they shrink, in the other picture. The sizes are the dialog's, in the measure of the life's bar here.
# OURS: where a picture is missing a plain colour; the dialog's frame and its flicker are not drawn. Gives its height.
var _stagger_pictures := {}      # handle -> Texture2D, or false
var _stagger_heard := {}         # the one whose stagger's sound was played: [node's id]
func _draw_stagger(a: Dictionary, top: Vector2, w: float) -> float:
	var fight = view.get("combat")
	if fight == null or minimap == null or not Rules.flag("hud.stagger_bar", true) or not Stagger.can(fight.monster(int(a.get("actor", -1)))):
		return 0.0
	if Stagger._bar == null and Game.busy:
		return 0.0
	var b: Dictionary = Stagger.bar(Game.storage)
	if b.is_empty() or float(b.life) <= 0.0:
		return 0.0
	for x in ["fill", "lasts", "sign_off", "sign_on"]:      # (all at once: the sound's reading keeps the storage later)
		_stagger_picture(int(b[x]))
	var on := Stagger.is_on(a)
	var who: int = a.node.get_instance_id() if is_instance_valid(a.get("node")) else 0
	if on and not _stagger_heard.has(who):
		_stagger_heard = {who: true}
		UiSound.play_sound(Game.storage, int(b.sound), "stagger")
	elif not on:
		_stagger_heard.erase(who)
	var k := w / float(b.life)
	var half := Vector2(float(b.wide), float(b.high)) * k
	var tall := Vector2(float(b.sign[0]), float(b.sign[1])) * k
	var mid := top + Vector2(0.0, maxf(half.y, tall.y) * 0.5)
	var whole := Rect2(mid - half * Vector2(1.0, 0.5), half * Vector2(2.0, 1.0))
	_over_list.draw_rect(whole.grow(1.0), Color(0, 0, 0, 0.8))
	var long := half.x * Stagger.part(a)
	var fill = _stagger_picture(int(b.lasts if on else b.fill))
	for r in [Rect2(mid - Vector2(long, half.y * 0.5), Vector2(long, half.y)), Rect2(mid - Vector2(0.0, half.y * 0.5), Vector2(long, half.y))]:
		if fill is Texture2D:
			_over_list.draw_texture_rect(fill, r, false)
		else:
			_over_list.draw_rect(r, Color(0.85, 0.7, 0.3))
	var sign = _stagger_picture(int(b.sign_on if on else b.sign_off))
	if sign is Texture2D:
		_over_list.draw_texture_rect(sign, Rect2(mid - tall * 0.5, tall), false)
	return maxf(half.y, tall.y)


func _stagger_picture(handle: int):
	if handle != 0 and not _stagger_pictures.has(handle) and not Game.busy:
		var t: Texture2D = minimap.image(handle)
		_stagger_pictures[handle] = t if t != null else false
	return _stagger_pictures.get(handle, false)


# The names of the states of a body (combat.gd state_looks.gd), under the target's bar and over the hero's own.
# OURS: words and places; the game shows a sign over the body (its particles) and pictures by the hero's bar.
# Rules "hud.state_names", "hud.hero_states_up".
func _draw_states(on: Dictionary, at: Vector2, k: float) -> void:
	var fight = view.get("combat")
	if fight == null or not on.has("states") or not Rules.flag("hud.state_names", true):
		return
	var line := ", ".join(PackedStringArray(fight.looks.names(Game.storage, on)))
	if line == "":
		return
	var font := get_theme_default_font()
	var fs := maxi(11, int(20.0 * k))
	var x := at.x - font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5
	_over_list.draw_string_outline(font, Vector2(x, at.y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85))
	_over_list.draw_string(font, Vector2(x, at.y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.86, 0.78, 0.62))


# The pictures of what the hero's skills give him while it lasts (hero_guard.gd shown: PowerDefinition.arBuffs[].hIcon, else the
# skill's own), darkened from the top as its time goes, and what is left of his barriers as a number.
# OURS: the place, the size, the shade, the number. Rules "hud.gains_px", "hud.gains_up".
func _draw_gains(guard, at: Vector2, k: float) -> void:
	var all: Array = guard.shown()
	if all.is_empty() or minimap == null:
		return
	var px := Rules.num("hud.gains_px", 44.0) * k
	var x := at.x - all.size() * px * 0.55
	for g in all:
		if not _service_icons.has(g.icon):
			if Game.busy:
				continue
			var t: Texture2D = minimap.image(g.icon)
			_service_icons[g.icon] = t if t != null else false
		if _service_icons[g.icon] is Texture2D:
			var r := Rect2(x, at.y - px, px, px)
			_over_list.draw_texture_rect(_service_icons[g.icon], r, false)
			r.size.y *= 1.0 - clampf(float(g.left) / maxf(0.01, float(g.of)), 0.0, 1.0)
			_over_list.draw_rect(r, Color(0, 0, 0, 0.6))
			if int(g.get("n", 0)) > 1:
				var many := Vector2(x + px * 0.6, at.y - 3.0 * k)
				_over_list.draw_string_outline(get_theme_default_font(), many, str(int(g.n)), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(10, int(17.0 * k)), 4, Color(0, 0, 0, 0.85))
				_over_list.draw_string(get_theme_default_font(), many, str(int(g.n)), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(10, int(17.0 * k)), Color.WHITE)
			x += px * 1.1
	if guard.barrier() > 0.0:
		_over_list.draw_string_outline(get_theme_default_font(), Vector2(x + 4.0 * k, at.y), "%d" % ceili(guard.barrier()), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(11, int(20.0 * k)), 4, Color(0, 0, 0, 0.85))
		_over_list.draw_string(get_theme_default_font(), Vector2(x + 4.0 * k, at.y), "%d" % ceili(guard.barrier()), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(11, int(20.0 * k)), Color(0.8, 0.85, 0.95))


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_work(dt)
	Steps.part("the interface", t0)


# The bars of an event's phase under its objective (quest_bars.gd).
const QuestBars = preload("res://viewer/quest_bars.gd")
func _bars_tick() -> void:
	var o = quest_entry.find_child("objective_0", true, false) if quest_entry != null and is_instance_valid(quest_entry) else null
	if o != null and QuestBars.show(o, QuestBars.now(goal_from)):
		_layout_tracker()


func _work(dt: float) -> void:
	_bars_tick()
	if _prompts_of != Controls.changes and not _key_labels.is_empty():
		_show_prompts()
	if _later_from > 0:
		_later_worst = maxf(_later_worst, dt)
	if view != null and view.hero != null and "life_max" in view.hero and float(view.hero.life_max) > 0.0:
		life = float(view.hero.life) / float(view.hero.life_max)
	# the experience bar reads the bar's record and its pictures: not while the loading thread
	# reads the game's files (the storage is one for both)
	if not _xp_built and bar_root != null:
		_xp_built = true
		_on_worker(_read_experience, _build_experience)
	if view != null and view.hero != null:
		if _resource_mat != null and "resource_max" in view.hero:
			_resource_mat.set_shader_parameter("fill", float(view.hero.resource) / float(view.hero.resource_max) if float(view.hero.resource_max) > 0.0 else 0.0)
		_skills_tick(view.hero)
	# the part of his level the hero has (combat.gd gain; the scene's `combat` holds stats.gd)
	if _xp_clip != null and view != null and view.hero != null and "experience" in view.hero and view.get("combat") != null:
		var st = view.combat.stats
		var past: bool = int(view.hero.level) >= st.level_cap() and "paragon_level" in view.hero   # paragon's part, in the same bar
		var need: int = st.paragon_to_next(int(view.hero.paragon_level)) if past else st.xp_to_next(int(view.hero.level))
		experience = float(view.hero.paragon_experience if past else view.hero.experience) / float(need) if need > 0 else 0.0
	_gather.call_deferred()
	if world_draw != null:
		_overhead_marks()
		_offer_marks()
	_clock_t -= dt
	if _clock_t <= 0.0 and minimap != null:
		_clock_t = 1.0
		var t := Time.get_time_dict_from_system()
		var c = minimap.nodes.get("clock")
		if c is Label:
			c.text = "%d:%02d" % [int(t.hour), int(t.minute)]
		# the time-of-day icon (ours: sunrise and sunset round the weather's 6:00 and 18:00 change)
		var tod := Weather.time_of_day()
		var which := "timeofday_night"
		if tod >= 0.23 and tod < 0.27:
			which = "timeofday_sunrise"
		elif tod >= 0.27 and tod < 0.73:
			which = "timeofday_day"
		elif tod >= 0.73 and tod < 0.77:
			which = "timeofday_sunset"
		for n in ["timeofday_night", "timeofday_day", "timeofday_sunset", "timeofday_sunrise"]:
			var w = minimap.nodes.get(n)
			if w is Control:
				w.visible = n == which


# ---- the map ----

# Each loaded scene's minimap mask: the scene viewer's prop holders carry the scene's name and origin.
func _read_tiles() -> void:
	if view == null or view.world == null:
		return
	# The first scenes' tiles were a second of the HUD's build (the list of map textures, each
	# tile's texture read, its painting a pixel at a time): all of it is one job of the game's
	# worker now (_first_tiles_read), and the tiles are there when it ends; the loading picture
	# waits for them (loading_gone). The cover is made now, over the squares of all the scenes
	# (one without a map texture is under it too: the same closed colour as beside the map).
	var squares: Array = []
	var wanted: Array = []
	for h in view.world.get_children():
		if not h.has_meta("scene_name"):
			continue
		var o: Vector3 = (h as Node3D).position
		var at := Vector2(o.x, o.y)
		var side: Vector2 = h.get_meta("scene_size", Vector2(96.0, 96.0))
		squares.append(Rect2(at, side))
		wanted.append([String(h.get_meta("scene_name")), at, side, h.get_instance_id()])
		_first_tiles[h.get_instance_id()] = true
	if not wanted.is_empty():
		var known: Dictionary = _mmaps
		_first_tiles_work = func(): return _first_tiles_read(Game.storage, wanted, known)
		_on_worker(_first_tiles_work, _first_tiles_taken)
	print("hud: %d scenes' minimap tiles asked of the worker" % wanted.size())
	if view.has_signal("chunks_changed") and not view.chunks_changed.is_connected(_on_chunks_changed):
		view.chunks_changed.connect(_on_chunks_changed)
	if squares.is_empty():
		return
	_reveal_r = float(_ui_globals().get("flMinimapRevealRadius", _reveal_r))
	for r in squares:
		_fog_rect = r if _fog_rect.size == Vector2.ZERO else _fog_rect.merge(r)
	_fog = Image.create(maxi(1, int(_fog_rect.size.x / FOG_M)), maxi(1, int(_fog_rect.size.y / FOG_M)), false, Image.FORMAT_RGBA8)
	_fog.fill(CLOSED_COLOR)
	_fog_tex = ImageTexture.create_from_image(_fog)
	print("hud: the map uncovers %.0f m round the hero" % _reveal_r)


# On the worker: the map textures by scene name (when not known yet) and each wanted scene's
# tile, read and painted. `wanted`: [scene name, origin, side, the holder's id].
var _first_tiles := {}               # the holders whose first tile is with the worker
var _first_tiles_work := Callable()  # the job, until it is taken
func _first_tiles_read(st, wanted: Array, known: Dictionary) -> Dictionary:
	var from := Time.get_ticks_msec()
	var maps: Dictionary = known.duplicate()
	if maps.is_empty():
		for e in st.toc_entries(MMAP_GROUP):
			var n := String(e.name)
			if n.begins_with("mmap_"):
				maps[n.trim_prefix("mmap_")] = int(e.id)
	var made: Array = []
	for w in wanted:
		var sno := int(maps.get(String(w[0]), -1))
		if sno <= 0:
			continue
		var d: Dictionary = st.texture_image(sno, 1)
		if d.is_empty():
			d = st.texture_image(sno, 0)
		if d.is_empty():
			continue
		var img := Image.create_from_data(int(d.width), int(d.height), false, Image.FORMAT_RGBA8, d.rgba)
		made.append([_parchment(img), w[1], w[2], w[3]])
	return {"maps": maps, "tiles": made, "ms": Time.get_ticks_msec() - from}


func _first_tiles_taken(got) -> void:
	_first_tiles_work = Callable()
	_first_tiles = {}
	if not (got is Dictionary):
		return
	_mmaps = got.maps
	for t in got.tiles:
		if not is_instance_id_valid(int(t[3])):
			continue   # left behind meanwhile
		_tiles.append([ImageTexture.create_from_image(t[0]), t[1], t[2], int(t[3])])
		_grow_fog(Rect2(t[1], t[2]))
	print("hud: %d minimap tiles (read and painted on the worker in %d ms)" % [(got.tiles as Array).size(), int(got.ms)])
	if map_draw != null:
		map_draw.queue_redraw()


# The world comes and goes by chunks (scenes.gd): the tiles of chunks left behind go, and a chunk
# that came gets its tile. Its mask is the one the scene viewer read for the walk grid (the holder's
# "map_mask": bytes, width, height, metres), at half size as the tiles read here (the texture's
# level 1), painted off the main thread.
var _tile_jobs := {}
func _on_chunks_changed() -> void:
	if view == null or view.world == null:
		return
	var live := {}
	for h in view.world.get_children():
		if h.has_meta("scene_name"):
			live[h.get_instance_id()] = h
	_tiles = _tiles.filter(func(t): return live.has(t[3]))
	var have := {}
	for t in _tiles:
		have[t[3]] = true
	for id in live:
		var h: Node3D = live[id]
		if have.has(id) or _tile_jobs.has(id) or _first_tiles.has(id) or not h.has_meta("map_mask"):
			continue
		var m: Array = h.get_meta("map_mask")
		var at := Vector2(h.position.x, h.position.y)
		_tile_jobs[id] = Pool.add(func():
			var img := Image.create_from_data(int(m[1]), int(m[2]), false, Image.FORMAT_L8, m[0])
			img.resize(maxi(1, int(m[1]) / 2), maxi(1, int(m[2]) / 2), Image.INTERPOLATE_BILINEAR)
			_tile_made.call_deferred(id, _parchment(img), at, m[3]))
	if map_draw != null:
		map_draw.queue_redraw()


# The loading picture has left (prologue.gd): the sheets of pictures the windows asked for by
# now are the ones to read under the picture next time, the rest of the list is read in the
# background (ui_dialog.gd read_ahead): a short job whenever the worker is idle, so the world's
# stream is not held.
var _later_asked := false
var _later_from := 0        # for the log: when the reading began, its jobs, the longest frame meanwhile
var _later_jobs := 0
var _later_worst := 0.0
func loading_gone() -> void:
	if _later_asked:
		return
	_later_asked = true
	# the first map tiles are read and painted on the worker (_read_tiles): the picture leaves
	# with them in place. A job not begun yet (the worker had another) is done here instead; one
	# in flight is waited for, and its tiles are taken by the deferred call that follows it, later
	# in this same frame, before it is drawn.
	var wait_from := Time.get_ticks_msec()
	var how := "in place before"
	if _first_tiles_work.is_valid():
		var queued := -1
		for i in _worker_jobs.size():
			if _worker_jobs[i][0] == _first_tiles_work:
				queued = i
		Game.wait_worker()
		if queued >= 0:
			how = "read here, the worker had not begun them"
			var work := _first_tiles_work
			_worker_jobs.remove_at(queued)
			_first_tiles_taken(work.call())
		else:
			how = "waited for on the worker"
	print("hud: the loading picture leaves: %d map tiles, %s (%d ms)" % [_tiles.size(), how, Time.get_ticks_msec() - wait_from])
	UiDialog.shown()
	_later_from = Time.get_ticks_msec()
	_read_later()


# Whether sounds wait to be read (prologue.gd sets it: the clip sounds' line). They are wanted from
# the play's first frame, the late sheets only when a window is opened: a job of the late sheets
# does not start while it says true. Ours (rule ui.read_later_sounds_wait): for no longer than
# this many seconds in all, so that a line that never empties does not hold the sheets for good.
var sounds_waiting := Callable()
var _later_waited := 0.0


func _read_later() -> void:
	if sounds_waiting.is_valid() and bool(sounds_waiting.call()) and _later_waited < Rules.num("ui.read_later_sounds_wait", 30.0):
		_later_waited += 0.2
		if is_inside_tree():
			get_tree().create_timer(0.2).timeout.connect(_read_later)
		return
	var budget: int = Rules.whole("ui.read_later_job_usec", 40000)   # ours (rule ui.read_later_job_usec)
	_on_worker(func(): return UiDialog.read_later(Game.storage, budget), func(done):
		_later_jobs += 1
		var made := UiDialog.adopt_later()
		if done:
			print("hud: the late sheets of pictures read in %d ms after the loading picture left, %d jobs (the last made %d textures), the longest frame meanwhile %d ms" % [
				Time.get_ticks_msec() - _later_from, _later_jobs, made, int(_later_worst * 1000.0)])
			_later_from = 0
			UiDialog.drop_ahead()
		elif is_inside_tree():
			_read_later())


# A tile still being painted runs this node's code: it ends before the node goes.
func _exit_tree() -> void:
	UiDialog.note_used()   # the sheets asked for in the whole run, for the next run's list
	for id in _tile_jobs:
		Pool.take(int(_tile_jobs[id]))
	_tile_jobs = {}


func _tile_made(id: int, img: Image, at: Vector2, size: Vector2) -> void:
	if _tile_jobs.has(id):
		Pool.take(int(_tile_jobs[id]))   # ended: the pool lets it go
	_tile_jobs.erase(id)
	if not is_instance_id_valid(id):
		return   # left behind meanwhile
	_tiles.append([ImageTexture.create_from_image(img), at, size, id])
	_grow_fog(Rect2(at, size))
	if map_draw != null:
		map_draw.queue_redraw()


# The cover grows to hold a new tile; what was uncovered stays so.
func _grow_fog(r: Rect2) -> void:
	if _fog == null:
		return
	var nr := _fog_rect.merge(r)
	if nr.is_equal_approx(_fog_rect):
		return
	var img := Image.create(maxi(1, int(nr.size.x / FOG_M)), maxi(1, int(nr.size.y / FOG_M)), false, Image.FORMAT_RGBA8)
	img.fill(CLOSED_COLOR)
	img.blit_rect(_fog, Rect2i(0, 0, _fog.get_width(), _fog.get_height()), Vector2i((_fog_rect.position - nr.position) / FOG_M))
	_fog = img
	_fog_rect = nr
	_fog_tex = ImageTexture.create_from_image(_fog)


# Uncovers the map round the hero's place (when he has moved 2 m since the last time).
func _uncover(at: Vector2) -> void:
	if _fog == null or at.distance_to(_fog_at) < 2.0:
		return
	_fog_at = at
	var c := (at - _fog_rect.position) / FOG_M
	var r := _reveal_r / FOG_M
	for y in range(maxi(0, int(c.y - r)), mini(_fog.get_height(), int(c.y + r) + 1)):
		for x in range(maxi(0, int(c.x - r)), mini(_fog.get_width(), int(c.x + r) + 1)):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d >= r:
				continue
			var a := clampf((d - (r - FOG_EDGE / FOG_M)) / (FOG_EDGE / FOG_M), 0.0, 1.0)
			var px := _fog.get_pixel(x, y)
			if px.a > a:
				px.a = a
				_fog.set_pixel(x, y, px)
	_fog_tex.update(_fog)


# The mask coloured: open way, rock, and a darker line where they meet.
func _parchment(mask: Image) -> Image:
	var w := mask.get_width()
	var h := mask.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var v := mask.get_pixel(x, y).r
			var c := CLOSED_COLOR.lerp(OPEN_COLOR, smoothstep(0.35, 0.65, v))
			var edge := 1.0 - absf(v - 0.5) * 2.0
			out.set_pixel(x, y, c.lerp(EDGE_COLOR, clampf(edge * 1.4 - 0.4, 0.0, 1.0)))
	return out


# World (scene space, Z up) to the map window: the hero in the middle, the camera's forward up.
func _draw_map() -> void:
	var t0 := Time.get_ticks_usec()
	_map_list.begin()
	_draw_map_window()
	if _map_list.changed():
		map_draw.queue_redraw()
	Game.part("the minimap drawn", t0)


# The world's devices on the minimap (devices.gd marks), looked up a few times a second.
var _device_marks := []
var _device_marks_at := -1000
func _draw_devices(hero: Vector3, ang: float, px: float, sz: Vector2) -> void:
	var d = view.get("devices")
	if d == null or minimap == null:
		return
	if Time.get_ticks_msec() - _device_marks_at > 300:
		_device_marks_at = Time.get_ticks_msec()
		_device_marks = d.marks(hero)
	for m in _device_marks:
		var p := _screen(Vector2(m.position.x - hero.x, m.position.y - hero.y), ang, px)
		if absf(p.x) > sz.x * 0.5 or absf(p.y) > sz.y * 0.5:
			continue
		if bool(m.get("under_fog", false)) and not _is_open_at(Vector2(m.position.x, m.position.y)):
			continue
		if not _service_icons.has(m.icon):
			if Game.busy:
				continue
			var t: Texture2D = minimap.image(m.icon)
			_service_icons[m.icon] = t if t != null else false
		if _service_icons[m.icon] is Texture2D:
			var s: Vector2 = Vector2.ONE * preload("res://viewer/rules.gd").num("hud.service_map_px", 24.0)
			_map_list.draw_texture_rect(_service_icons[m.icon], Rect2(p - s * 0.5, s), false)


# Whether the minimap is uncovered there (a place outside the cover's square counts as open).
func _is_open_at(p: Vector2) -> bool:
	if _fog == null:
		return true
	var at := Vector2i(((p - _fog_rect.position) / FOG_M).floor())
	return not Rect2i(Vector2i.ZERO, _fog.get_size()).has_point(at) or _fog.get_pixelv(at).a < 0.5


func _draw_map_window() -> void:
	if view == null or view.hero == null:
		return
	var sz: Vector2 = map_draw.size
	var px := sz.x / MAP_METRES             # map pixels per metre
	var hero: Vector3 = view.hero.position
	var fwd := _camera_forward()
	var ang := atan2(fwd.x, fwd.y)          # turn so that `fwd` points up
	_map_list.draw_rect(Rect2(Vector2.ZERO, sz), CLOSED_COLOR)
	_map_list.draw_set_transform(sz * 0.5, 0.0, Vector2.ONE)
	for t in _tiles:
		# a scene's mask: its x across from the scene's origin, its rows along +y (MASK_* below)
		var o: Vector2 = t[1]
		var s: Vector2 = t[2]
		var corners := [Vector2(0, 0), Vector2(s.x, 0), s, Vector2(0, s.y)]
		var pts := PackedVector2Array()
		var uvs := PackedVector2Array()
		for c in corners:
			var wpt: Vector2 = o + c - Vector2(hero.x, hero.y)
			pts.append(_screen(wpt, ang, px))
			uvs.append(_mask_uv(c / s))
		_map_list.draw_colored_polygon(pts, Color.WHITE, uvs, t[0])
	if _fog_tex != null:
		_uncover(Vector2(hero.x, hero.y))
		var fp := PackedVector2Array()
		var fu := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
		for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			fp.append(_screen(_fog_rect.position + c * _fog_rect.size - Vector2(hero.x, hero.y), ang, px))
		_map_list.draw_colored_polygon(fp, Color.WHITE, fu, _fog_tex)
	# where the thing is to be looked for (quest_runner.gd regions: the circles and polygons of the quest's record),
	# as GlobalUIData.tRegions has it (world_map.gd region_look)
	var look: Dictionary = preload("res://viewer/world_map.gd").region_look(_ui_globals(), 1 if _quest_kind() == 4 else 2)
	for rg in (goal_from.regions if goal_from != null and is_instance_valid(goal_from) and goal_from.get("regions") is Array else []):
		var line := PackedVector2Array()
		for i in (rg.points.size() if rg.has("points") else 32):
			var wp: Vector2 = rg.points[i] if rg.has("points") else rg.at + Vector2.from_angle(TAU * i / 32.0) * float(rg.r)
			line.append(_screen(wp - Vector2(hero.x, hero.y), ang, px))
		if not Geometry2D.triangulate_polygon(line).is_empty():
			_map_list.draw_colored_polygon(line, look.get("inner", Color(GOAL_COLOR, 0.2)))
		line.append(line[0])
		_map_list.draw_polyline(line, look.get("outer", Color(GOAL_COLOR, 0.7)), float(look.get("wide", 1.5)))
	_draw_devices(hero, ang, px, sz)
	for gt: Vector3 in (goal_from.indicators if goal_from != null and is_instance_valid(goal_from) else []):
		var gp := _screen(Vector2(gt.x - hero.x, gt.y - hero.y), ang, px)
		var lim := sz * 0.5 - Vector2(8, 8)
		var k := maxf(absf(gp.x) / lim.x, absf(gp.y) / lim.y)
		if k > 1.0:
			gp /= k
		var icon := _quest_icon()
		if icon == null and not _icon_read():
			continue   # still read
		if icon != null:
			var isz := Vector2(QUEST_ICON_PX, QUEST_ICON_PX)
			_map_list.draw_texture_rect(icon, Rect2(gp - isz * 0.5, isz), false)
		else:
			var d := 6.0
			var dia := PackedVector2Array([gp + Vector2(0, -d), gp + Vector2(d, 0), gp + Vector2(0, d), gp + Vector2(-d, 0)])
			_map_list.draw_colored_polygon(dia, GOAL_COLOR)
			dia.append(dia[0])
			_map_list.draw_polyline(dia, Color(0.1, 0.08, 0.06), 1.5)
	# who offers a quest within the map window
	for m in (side_play.places() if side_play != null and is_instance_valid(side_play) else []):
		var op := _screen(Vector2(m.at.x - hero.x, m.at.y - hero.y), ang, px)
		if absf(op.x) > sz.x * 0.5 or absf(op.y) > sz.y * 0.5:
			continue
		var oi := _quest_icon("hIconAvailable", int(m.prio))
		if oi != null:
			_map_list.draw_texture_rect(oi, Rect2(op - Vector2.ONE * QUEST_ICON_PX * 0.5, Vector2.ONE * QUEST_ICON_PX), false)
		elif _icon_read("hIconAvailable", int(m.prio)):
			_map_list.draw_colored_polygon(PackedVector2Array([op + Vector2(0, -6), op + Vector2(6, 0), op + Vector2(0, 6), op + Vector2(-6, 0)]), SIDE_COLOR)
	# the persons and things of service within the map window: their service's mark; a person with
	# talks of their own (talks.gd, as _draw_talk_marks over the head): the plate with three dots,
	# small (ours: the game's picture for it is not found in its records)
	# Ours: a plate that would stand on a mark already drawn is left out (people at one table are
	# one dot at the map's scale: rule hud.talk_map_gap, px between marks' middles), the services'
	# marks first; rule hud.talk_map_mark turns the plates off altogether.
	if view.hero.get("ambient") != null:
		var amb = view.hero.ambient
		var plates: bool = preload("res://viewer/rules.gd").flag("hud.talk_map_mark", true)
		var gap: float = preload("res://viewer/rules.gd").num("hud.talk_map_gap", 16.0)
		var drawn: Array[Vector2] = []
		var talkers: Array[Vector2] = []
		for a in amb.speakers_near(hero, MAP_METRES * 0.75):   # (its corners lie 0.71 of its side away)
			if not is_instance_valid(a.node) or not (a.node as Node3D).visible:
				continue
			var ap: Vector3 = (a.node as Node3D).position
			var sp := _screen(Vector2(ap.x - hero.x, ap.y - hero.y), ang, px)
			if absf(sp.x) > sz.x * 0.5 or absf(sp.y) > sz.y * 0.5:
				continue
			var st := _service_icon(a)
			if st != null:
				var map_px: float = preload("res://viewer/rules.gd").num("hud.service_map_px", 24.0)
				var ss := Vector2(map_px, map_px)
				_map_list.draw_texture_rect(st, Rect2(sp - ss * 0.5, ss), false)
				drawn.append(sp)
			elif plates and amb.has_method("has_talks") and amb.has_talks(a):
				talkers.append(sp)
		for tp in talkers:
			var free := true
			for d in drawn:
				if d.distance_to(tp) < gap:
					free = false
					break
			if not free:
				continue
			drawn.append(tp)
			var pr := Rect2(tp - Vector2(7, 5), Vector2(14, 9))
			_map_list.draw_rect(pr, Color(0.93, 0.92, 0.88))
			_map_list.draw_rect(pr, Color(0.1, 0.1, 0.1), false, 1.0)
			for i in 3:
				_map_list.draw_circle(pr.position + Vector2(3.5 + 3.5 * i, 4.5), 0.9, Color(0.15, 0.15, 0.15))
	# the hero's arrow (ours), turned with the hero's facing
	var face := Vector2(cos(view.hero.rotation.z), sin(view.hero.rotation.z))
	var f := _screen(face, ang, 1.0).normalized() * 9.0
	var r := Vector2(-f.y, f.x) * 0.6
	_map_list.draw_colored_polygon(PackedVector2Array([f, -f * 0.6 + r, -f * 0.3, -f * 0.6 - r]), Color(0.97, 0.95, 0.9))
	_map_list.draw_polyline(PackedVector2Array([f, -f * 0.6 + r, -f * 0.3, -f * 0.6 - r, f]), Color(0.1, 0.08, 0.06), 1.5)
	_map_list.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# A world offset (metres, x east-ish, y north-ish of the scene space) on the map, before the centre.
func _screen(w: Vector2, ang: float, px: float) -> Vector2:
	var r := w.rotated(ang)
	return Vector2(r.x, -r.y) * px


# The mask is the scene transposed: its rows run along the scene's +x, its columns along +y (fitted
# against the places the hero can reach in Sanctuary_Eastern_Continent_N10_E01: 0.40, the next of the
# eight turns 0.24). Scenes are placed unturned here (the chunk's rotation is not applied).
const MASK_SWAP := true
const MASK_FLIP_U := false
const MASK_FLIP_V := false
func _mask_uv(c: Vector2) -> Vector2:
	var u := c.y if MASK_SWAP else c.x
	var v := c.x if MASK_SWAP else c.y
	return Vector2(1.0 - u if MASK_FLIP_U else u, 1.0 - v if MASK_FLIP_V else v)


# The camera's forward on the ground, in scene space.
func _camera_forward() -> Vector2:
	var cam = view.camera
	if cam == null or view.world == null:
		return Vector2(0, 1)
	var inv: Basis = (view.world as Node3D).global_transform.basis.inverse()
	var f: Vector3 = inv * (-(cam as Node3D).global_transform.basis.z)
	var g := Vector2(f.x, f.y)
	return g.normalized() if g.length() > 1e-3 else Vector2(0, 1)


# ---- saving (save_game.gd's "map" part) ----
# The minimap's cover (what the hero has uncovered), by world: its square in world metres, its
# grain and its pixels (RGBA8, zstd, base64; only the alpha is read back). A cover of another
# square of the same world is laid over this one where they meet; another grain is not read.
var save_world := -1            # the world's SNO (the prologue sets it)
var _saved_map := {}


func to_save() -> Dictionary:
	var out: Dictionary = _saved_map.duplicate(true)
	if _fog == null or save_world <= 0:
		return out
	if not (out.get("worlds") is Dictionary):
		out["worlds"] = {}
	var raw := _fog.get_data()
	out.worlds[str(save_world)] = {"rect": [_fog_rect.position.x, _fog_rect.position.y, _fog_rect.size.x, _fog_rect.size.y],
		"m": FOG_M, "w": _fog.get_width(), "h": _fog.get_height(),
		"cover": Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_ZSTD))}
	return out


func from_save(d: Dictionary) -> void:
	_saved_map = d
	var e = (d.get("worlds", {}) as Dictionary).get(str(save_world)) if d.get("worlds") is Dictionary else null
	if _fog == null or not (e is Dictionary) or not is_equal_approx(float(e.get("m", 0.0)), FOG_M):
		return
	var w := int(e.get("w", 0))
	var h := int(e.get("h", 0))
	var rect = e.get("rect")
	if w <= 0 or h <= 0 or not (rect is Array) or rect.size() < 4:
		return
	var raw := Marshalls.base64_to_raw(String(e.get("cover", ""))).decompress(w * h * 4, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != w * h * 4:
		return
	var off := Vector2i(((Vector2(rect[0], rect[1]) - _fog_rect.position) / FOG_M).round())
	var n := 0
	for y in h:
		var ty := y + off.y
		if ty < 0 or ty >= _fog.get_height():
			continue
		for x in w:
			var a := raw[(y * w + x) * 4 + 3]
			var tx := x + off.x
			if a == 255 or tx < 0 or tx >= _fog.get_width():
				continue
			var px := _fog.get_pixel(tx, ty)
			if px.a > a / 255.0:
				px.a = a / 255.0
				_fog.set_pixel(tx, ty, px)
				n += 1
	_fog_tex.update(_fog)
	print("hud: from the save: %d m² of the map uncovered" % int(n * FOG_M * FOG_M))
