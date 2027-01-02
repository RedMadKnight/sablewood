# S8 M9 (docs/10): the game's start: a title menu, then the class choice with the hero shown in
# 3D (its body from hero_body.gd, its pose from the class's front-end anim set), then play in the
# scene viewer. Our own screens until the game's UI is read (docs/11); the classes, bodies and
# poses come from the game's data.
#   --menu-class=<n> [--menu-female] --menu-shot=<png>: open the class choice on class n, save a
#   picture and quit (checks without a person). --menu-play: press Play after the picture.
#   --menu-screen=body|custom: the picture is of the body type or the customization screen.
#   --menu-zoom=0..1: the customization camera toward the face; --menu-pick=eye:13,makeup:3: the
#   panel's picks (list indices) for the picture.
#   --ui-dump=<dialog SNO>: print a UI dialog's control tree and quit.
# M12 (docs/10): the class choice is the game's own screen, Frontend_Character_Selection
# (1698080), drawn by ui_dialog.gd over the 3D hero; --menu-own draws our own list instead. After
# it, as in the game: the body type (both heroes of the class side by side), then the
# customization (skin and hair colours), from FrontEnd_CharacterCreate_Overlay (479521) over the
# swamp scene.
extends Control

const ClipAnim = preload("res://viewer/clip_anim.gd")
const HeroBody = preload("res://viewer/hero_body.gd")
const MatRead = preload("res://viewer/igc_materials.gd")
const HeroCustom = preload("res://viewer/hero_custom.gd")
const HeroSelect = preload("res://viewer/hero_select.gd")
const SaveGame = preload("res://viewer/save_game.gd")   # the characters' saved games: the list, Graj continues one
const UiDialog = preload("res://viewer/ui_dialog.gd")
const GameText = preload("res://viewer/game_text.gd")
const Rules = preload("res://viewer/rules.gd")
const UiControls = preload("res://viewer/ui_controls.gd")

# Player actors (group 1), male and female, as the game names them.
# Player actors (group 1), male and female; "label": the class's title in the FrontEnd string
# list (477790), read in the game's language; "name" stands in until the texts are read.
const CLASSES := [
	{"name": "Barbarian", "pc": 169776, "label": "BarbarianTitle", "m": 176832, "f": 232657},
	{"name": "Druid", "pc": 131966, "label": "DruidTitle", "m": 338122, "f": 421560},
	{"name": "Necromancer", "pc": 199277, "label": "NecromancerTitle", "m": 430081, "f": 502576},
	{"name": "Rogue", "pc": 199275, "label": "RogueTitle", "m": 486910, "f": 223602},
	{"name": "Sorcerer", "pc": 131965, "label": "SorcererTitle", "m": 220940, "f": 72908},
	{"name": "Spiritborn", "pc": 1206232, "label": "SpiritbornTitle", "m": 1256872, "f": 1241729},
	{"name": "Paladin", "pc": 2079084, "label": "PaladinTitle", "m": 2081670, "f": 2131351},
	{"name": "Warlock", "pc": 2207749, "label": "WarlockTitle", "m": 2212714, "f": 2257570},
]
const FRONTEND_TEXTS := 477790
# The pose on the class choice, by anim set key; the first one the actor has is played. In the
# game's pictures the chosen class stands facing the camera: FrontEnd_Select_idle. The Create_* clips
# (unalert_idle, look_idle) are seated by the fire.
const POSE_KEYS := ["AnimKey_FrontEnd_Select_idle", "AnimKey_Neutral"]
const START_SCENE := 2591584  # Tristram (S15_Tristram_S01_E01)
const START_AT := "40,50"
const CLASS_DIALOG := 1698080
# The class choice's 3D scene (group 33): in the game every class stands in the same place, a rocky
# gorge, FrontEnd_CharacterCreate_X2_N01_W01 (checked against the game's pictures; X1's 1683591 is
# a jungle path and the base game's 504898 is not used there). The camera is camera marker 2 of its
# Camera markers (2400329): low and 5.9 m from the hero, as in the game's pictures; the hero stands
# on a hero spot of the Game layer (2400325), turned to the camera.
const CLASS_SCENE := 2400335
const CLASS_SCENES := [CLASS_SCENE, CLASS_SCENE, CLASS_SCENE, CLASS_SCENE, CLASS_SCENE, CLASS_SCENE, CLASS_SCENE, CLASS_SCENE]
# Body type and customization (docs/10 M12): the overlay dialog, its texts
# (FrontEnd_CharacterCreate) and its 3D scene, FrontEnd_CharacterCustomization_New_N01_W01.
const CC_DIALOG := 479521
const CC_TEXTS := 479540
const CUSTOM_SCENE := 603625
# The scene's Game layer holds marker set FrontEnd_CharacterCustomization_ClassTemplate_Master
# (665089) at this place and turn; in it each class's marker set sits at CUSTOM_SET_AT.
const CUSTOM_MASTER := [79.9612, 48.0662, -0.0421, 0.0, 0.0, -0.000434754, 0.99999988]
const CUSTOM_SET_AT := Vector3(-1.13, 0.14, 0.0)
# By CLASSES index: [the class set's turn (qz, qw), its camera markers 101 (the whole body, used on
# the body type) and 96 (close, used on the customization)] in the set's space. Sets: Barbarian
# 665097, Druid 665098, Necromancer 665103, Rogue 665096, Sorcerer 665099; the later classes'
# sets are not in the master: the Barbarian's is used.
const CAMS_BAR := [[-0.032, 0.999], [5.23, 0.72, 1.38, -0.041, 0.005, 0.991, -0.127], [2.87, 0.46, 1.58, -0.017, 0.002, 0.992, -0.127]]
const CUSTOM_CAMS := [CAMS_BAR,
	[[0.002, 1.0], [5.35, -0.53, 1.09, 0.0, 0.0, 1.0, 0.002], [2.56, -0.34, 1.67, 0.009, 0.0, 1.0, 0.019]],
	[[-0.032, 0.999], [4.94, -0.86, 1.38, -0.032, 0.006, 0.999, 0.029], [2.63, -0.39, 1.61, -0.001, 0.0, 1.0, 0.03]],
	[[-0.032, 0.999], [3.9, -0.52, 1.12, -0.03, 0.0, 0.999, 0.016], [2.3, -0.28, 1.25, 0.012, 0.0, 1.0, 0.016]],
	[[-0.032, 0.999], [4.52, 0.44, 1.19, -0.027, 0.005, 0.996, -0.09], [2.5, 0.1, 1.49, -0.001, 0.0, 0.999, -0.045]],
	CAMS_BAR, CAMS_BAR, CAMS_BAR]
# The overlay's parts not shown: the templates screen, the top tabs (their look is in other
# dialogs: our own tabs instead), the modals and the start queue.
const CC_HIDDEN := ["Character_Presets_Left", "Character_Presets_Right", "FrontEnd_CharacterCreate_MenuFull",
	"Modal_SelectDifficulty", "Modal_SeasonEternal", "FrontEnd_CharacterCreate_SelectDifficulty", "Start_Game_Queued",
	"Vignette_Overlay_EatClicks", "FrontEnd_CharacterCreate_Tab_Container", "FrontEnd_LicenseLabel", "ConsoleSigninAs",
	"FrontEnd_CharacterCreate_Rotate_DummyWindow_KBM", "BaseGameLogo"]
# Spiritborn, Paladin and Warlock are customized in their own class-select scenes (in the game's
# pictures the warlock's is red): the scene, the hero's spot (the Game layer's hardpoint), the body
# type screen's hardpoints (female, male) and camera (BodyType_Screen layer), the close camera
# (the class's szCharacterCustomizationCameraName; the spiritborn's from its nested customization
# set FrontEnd_CharacterCustomization_Spiritborn at (80, 48), turned 0.019).
# The character select: each class's select scene (PlayerClassDefinition snoCharacterSelectUIWorld),
# the hero on the Game layer's hardpoint 3376031437 and the class's szCharacterSelectCameraName
# camera (aFOV, here the height's angle). Filled per class below.
const SELECT_STAGES := [
	{"scene": 791111, "spot": Vector3(18.8314, 9.7893, 0.0277), "cam": [24.1569, 10.6284, 1.3973, -0.0349, 0.0027, 0.9963, -0.0779], "fov": 0.4189},
	{"scene": 504472, "spot": Vector3(80, 48, 0.021), "cam": [85.1114, 47.2986, 1.5297, -0.046, -0.0011, 0.9967, 0.0662], "fov": 0.4538},
	{"scene": 504482, "spot": Vector3(69.0892, 47.7669, 0.1457), "cam": [74.321, 48.5603, 1.527, -0.0322, 0.0025, 0.9965, -0.0769], "fov": 0.4538},
	{"scene": 504492, "spot": Vector3(58.9635, 11.5472, -0.0941), "cam": [63.5817, 11.0446, 1.1259, -0.0399, -0.0022, 0.9977, 0.0555], "fov": 0.4538},
	{"scene": 504502, "spot": Vector3(49.5099, 47.9235, 0.0368), "cam": [54.3244, 48.9125, 1.1042, -0.0139, 0.0014, 0.9947, -0.1018], "fov": 0.4538},
	{"scene": 1769092, "spot": Vector3(79.996, 48, 0.021), "cam": [84.9432, 47.3102, 1.1468, -0.0178, 0.001, 0.997, 0.0752], "fov": 0.4538},
	{"scene": 2178599, "spot": Vector3(79.996, 48, 0.021), "cam": [84.9432, 47.3102, 1.1468, -0.0178, 0.0011, 0.9973, 0.0716], "fov": 0.4538},
	{"scene": 2301388, "spot": Vector3(79.996, 48, 0.021), "cam": [84.9432, 47.3102, 1.1468, -0.0178, 0.001, 0.997, 0.0752], "fov": 0.4538},
]
const BODY_CAM_X := [85.18, 46.61, 1.32, -0.027, -0.003, 0.993, 0.113]
const CLASS_STAGES := {
	5: {"scene": 1769092, "origin": Vector3(80, 48, 0.02), "f": Vector3(79.75, 47.34, 0.03), "m": Vector3(80.19, 48.32, 0.04),
		"close": [82.651, 47.761, 1.5, 0.009, 0.0002, 1.0, 0.0]},
	6: {"scene": 2178599, "origin": Vector3(80, 48, 0.02), "f": Vector3(79.87, 47.25, 0.01), "m": Vector3(80.19, 48.32, 0.01),
		"close": [83.035, 47.776, 1.644, 0.0087, 0.0003, 1.0, 0.0003]},
	7: {"scene": 2301388, "origin": Vector3(80, 48, 0.02), "f": Vector3(79.95, 47.31, 0.04), "m": Vector3(80.17, 48.24, 0.04),
		"close": [83.035, 47.776, 1.644, 0.0087, 0.0003, 1.0, 0.0003]},
}
const BACKDROP_CAMERA := [85.36, 46.85, 1.07, -0.005, 0.002, 0.996, 0.093]
const HERO_SPOT := Vector3(79.48, 47.95, -0.07)
# The dialog's class buttons (template instances) and their class-specific controls, by CLASSES index.
const DIALOG_BUTTONS := ["Class_Barb", "Class_Druid", "Class_Necro", "Class_Rogue", "Class_Sorc", "Class_Spiritborn", "Class_Paladin", "Class_Warlock"]
const DIALOG_ICONS := ["Barbarian", "Druid", "Necromancer", "Rogue", "Sorcerer", "Spiritborn", "Paladin", "Warlock"]
const DIALOG_DETAILS := ["Bar", "Dru", "Nec", "Rog", "Sor", "Spi", "Pal", "War"]
# Controls the game shows only in some states (locks, offers, trailers, gamepad prompts, movies).
const DIALOG_HIDDEN := ["Expansion_Not_Owned", "X1_FreeTrial_Container", "X2_PrePurchase_Container", "SB_Trailer_Button",
	"X2_Trailer_Button", "Class_LT_Prompt", "Class_RT_Prompt", "Locked_State", "X1_D4_Logo", "X2_D4_Logo", "Undo_Delete",
	"ConsoleSigninAs", "CharacterSelect_Rotate_DummyWindow_KBM", "Class_Highlight_Movie", "Selection", "Overview_Text"]

var title_box: Control
var title_bg: Control = null     # the login screen's background and logo (dialog Login, 51689)
var splash_dlg: UiDialog = null  # the title's picture: the character select dialog's X2 splash (477785)
var _leaving := false            # the splash transition is playing (Single Player chosen)
var loading_box: Control = null  # the loading screen (LoadingScreen_Default, 394611) with the gates
var _bg_dialogs := []            # [UiDialog, root] scaled with the window
var boot: Control = null         # the start: black, then the game's logo (static) until all is read
var _boot_t0 := 0
var _game_button: Button = null  # the login's Exit button: the look of the title's buttons
var select_box: Control
var status: Label
var class_buttons: Array[Button] = []
var play_button: Button
var viewport: SubViewport
var stage: Node3D
var camera: Camera3D
var hero_nodes := []            # the heroes shown
var hero_specs := []            # the heroes to show (see _set_heroes)
var hero_cache := {}            # "actor:skin:hair" -> [info, glbs, clip]
var preload_specs := []         # [{"actor", "style"}]: read into hero_cache behind the shown ones
var _templates := {}            # "class:female" -> the class's first look for the gender
var _wait_keys := []            # the loading screen stands until these heroes
var _wait_scenes := []          # and these scenes are read
var _later_specs := []          # the creation's heroes, read once it is gone
var _class_keys := []           # the class choice's heroes (hero_cache keys), read before the other scenes
var _scenes_later := false      # the creation's other scenes wait for _class_keys
var _glb_cache := {}            # a part's key (_part_key) -> GLB (worker only)
var _part_uses := {}            # appearance -> {"skin", "eye", "hair"}: what its materials take (worker only)
var _clip_cache := {}           # actor -> its pose clip (worker only)
var screen := "class"           # class, body or custom
var shot_screen := ""
var _zoom := 0.0           # the customization camera: 0 the game's, 1 at the face (wheel, ↑ ↓)
var _custom_view := {}     # that camera's marker, the hero's spot
var _shot_picks := {}      # --menu-pick=eye:3,makeup:2: the panel's picks for a picture
var shot_taken := false
var backdrop_id := -1
var cc: UiDialog = null         # the overlay dialog (479521)
var cc_root: Control = null
var custom_box: Control = null  # the customization's panel and tabs
var custom_tabs: Array[Button] = []
var choice := 0
var female := false
var loading := false
var shot := ""
var shot_play := false
var class_names: Array = []    # the classes' titles as the game writes them
var hero_custom: VBoxContainer  # 10 M12: the customization tabs (hero_custom.gd)
var presets_box: Control = null  # the template screen's panel
var hsel: Control = null         # the character select screen (hero_select.gd)
var shown_hero := {}             # the hero shown there: its saved look
var legend_row: HBoxContainer = null
var legend_font: Font = null
var own_list: Control           # our own class list (before M12, and with --menu-own)
var own_ui := false
var dialog_root: Control = null
var dialog: UiDialog = null
var backdrops := {}              # scene id -> the scene viewer in backdrop mode
var backdrop_worlds := {}        # scene id -> its world (scene space) once shown


# The title's background: the game's login screen without its sign-in parts (we sign in nowhere)
# and without the publisher's mark.
const LOGIN_DIALOG := 51689
const LOGIN_HIDDEN := ["Login_Browser", "Email_Address", "Login_Button", "Version_Environment_Stack", "XB_SignedInAs",
	"Login_Queued", "OptionsButton", "ExitButton_X2", "Blizzard_Logo"]
# The loading screen before the character select: the game's dialog, its picture our choice from
# its loading pictures, 2DUI_LoadingScreen_Rivergate (the gates of the user's pictures), level 1.
# The login screen's picture: the game draws it from the character select dialog's X2 splash
# (sky, island, statues: the Lord of Hatred one), so the title builds that dialog with only it.
const SPLASH_DIALOG := 477785
const SPLASH_TRANSITION := 2445269   # X2_FrontEndSplash_Transition (group 90)
const SPLASH_HIDDEN := ["BackgroundFade", "CharacterSelect_Rotate_DummyWindow_KBM", "TopNav_Container",
	"CharacterListDetailsAndNews", "Legend_Container", "ConsoleSigninAs", "ModalCharacterRename1stOffence", "NewsLightBox",
	"Gamescon_CharacterInfo", "Splash_Transition_Storyboards", "Start_Game_Queued", "LoadingTakeover", "FrontEnd_MenuFull",
	"X1_SplashContainer", "Base_SplashContainer", "X2_FrontEndSplash_TransitionVFX", "X2_FrontEndSplash_TransitionVFX_Ractor"]
# The game's button looks (StyleButtons 3944, ptStyles): tiled styles for up, over, down, disabled.
const BTN_LARGE_FRAMED := [606807, 606808, 606809, 606810]
const BTN_SMALL_FRAMED_2 := [1997836, 1998299, 1998300, 1998301]
# The splash's VFX windows and their materials (477785, hOptionalUIWindowStyleFields.snoMaterial).
# Left out, our choice (the user, 2026-12-20: the game's title shows no moving water): the two water
# windows, X2_Splash_Parallax_Water_VFX (2448663) and X2_Splash_Parallax_Water_VFX_Front (2543487).
const SPLASH_VFX := {"X2_Splash_Parallax_VFX_Clouds": 2448879,
	"X2_Splash_Parallax_Midground_VFX_Fog": 2449042,
	"X2_Splash_Parallax_Background_VFX_Fog": 2543455, "X2_FrontEndSplash_Lighting": 2543682}
# Our own settings for some of them (ui_glow.gdshader): the clouds' distortion rides with them (at
# its own speed it pushed them back and forth).
const SPLASH_VFX_TUNE := {"X2_Splash_Parallax_VFX_Clouds": {"dist_evolve": 0.0}}
const LOADING_DIALOG := 394611
const LOADING_HIDDEN := ["Loading_StaticImageContainer", "Vignette", "Actor_HoradricSymbol", "Loading_Progress"]
const LoadingPictures = preload("res://viewer/loading_pictures.gd")
const Globals = preload("res://viewer/globals.gd")
const LOADING_FX_PICTURE := 2105201   # 2DUI_LoadingScreen_Rivergate: the picture loading_fx.gdshader fits


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--menu-class="):
			choice = clampi(int(a.trim_prefix("--menu-class=")), 0, CLASSES.size() - 1)
		elif a == "--menu-female":
			female = true
		elif a.begins_with("--menu-shot="):
			shot = a.trim_prefix("--menu-shot=")
		elif a.begins_with("--menu-screen="):
			shot_screen = a.trim_prefix("--menu-screen=")
		elif a.begins_with("--menu-heroes="):
			HeroSelect.save_path = a.trim_prefix("--menu-heroes=")
		elif a.begins_with("--menu-film="):
			_film(a.trim_prefix("--menu-film="))
		elif a.begins_with("--menu-pick="):
			for kv in a.trim_prefix("--menu-pick=").split(","):
				var two := kv.split(":")
				if two.size() == 2:
					_shot_picks[two[0]] = int(two[1])
		elif a.begins_with("--menu-zoom="):
			_zoom = clampf(float(a.trim_prefix("--menu-zoom=")), 0.0, 1.0)
		elif a == "--menu-play":
			shot_play = true
		elif a == "--menu-own" or a.begins_with("--ui-dump="):
			own_ui = true
	_build()
	Game.setup_audio()
	Game.opened.connect(func(ok, msg):
		_read_names()
		if ok and Game.has_definitions:
			_start_menu_music()
			await _boot_build()
		status.text = "Gotowe." if ok and Game.has_definitions else msg
		_end_boot()
		if ok and Game.has_definitions and select_box.visible:
			_show_class(choice))
	if Game.is_open:
		_read_names()
		if Game.has_definitions:
			(func():
				await _boot_build()
				_end_boot()).call_deferred()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ui-dump="):
			_ui_dump(int(a.trim_prefix("--ui-dump=")))
			return
	if not Game.is_open and Game.missing_in(Game.game_dir) != "" and DisplayServer.get_name() != "headless":
		_ask_folder(Game.game_dir)
	elif not Game.is_open and Game.game_dir != "":
		status.text = "Otwieram pliki gry…"
		Game.open(Game.game_dir)
	elif not Game.is_open:
		_end_boot()
	if shot != "" and shot_screen.begins_with("title"):
		_title_shot()
	elif shot != "":
		_to_select()


# The folder given is not the game's (moved, removed, another game's): says what it lacks and lets the player choose
# another, which is kept in the settings. Without one only the title stands.
func _ask_folder(dir: String) -> void:
	var pl := OS.get_locale_language() == "pl"
	var why: String = Game.missing_in(dir)
	print("menu: the game's files are not in \"%s\": %s" % [dir, why])
	var box := ConfirmationDialog.new()
	box.title = "Sablewood"
	box.dialog_text = ("Nie znaleziono plików gry Diablo IV.\n\nKatalog: %s\nPowód: %s\n\nWskaż katalog, w którym jest zainstalowana gra." if pl
		else "The files of Diablo IV were not found.\n\nFolder: %s\nReason: %s\n\nChoose the folder the game is installed in.") % [dir if dir != "" else "-", why]
	box.ok_button_text = "Wybierz katalog…" if pl else "Choose a folder…"
	box.cancel_button_text = "Anuluj" if pl else "Cancel"
	box.canceled.connect(func():
		box.queue_free()
		status.text = why
		_end_boot())
	box.confirmed.connect(func():
		var pick := FileDialog.new()
		pick.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		pick.access = FileDialog.ACCESS_FILESYSTEM
		pick.use_native_dialog = true
		pick.title = "Katalog gry Diablo IV" if pl else "The folder of Diablo IV"
		if DirAccess.dir_exists_absolute(dir):
			pick.current_dir = dir
		pick.canceled.connect(func():
			pick.queue_free()
			_ask_folder(dir))
		pick.dir_selected.connect(func(to: String):
			pick.queue_free()
			if Game.missing_in(to) != "":
				_ask_folder(to)
				return
			Game.settings.set_value("game", "dir", to)
			Game.settings.save(Game.SETTINGS_PATH)
			status.text = "Otwieram pliki gry…"
			Game.open(to))
		add_child(pick)
		pick.popup_centered(Vector2i(900, 600))
		box.queue_free())
	add_child(box)
	box.popup_centered()


# The title's music (Play_Music_FrontEnd), looped, once the folder is open.
var _menu_music_started := false
func _start_menu_music() -> void:
	if _menu_music_started:
		return
	_menu_music_started = true
	Game.run(func():
		return Game.storage.sound_ogg(1059165)   # Music_FrontEnd -> Play_Music_FrontEnd
	, func(ogg):
		if ogg is PackedByteArray and not (ogg as PackedByteArray).is_empty():
			Game.play_music(ogg)
		else:
			print("menu: no music: ", Game.storage.get_error()))
	Game.run(func():
		return Game.storage.sound_ogg(137607)   # Play_UI_Menu_Generic_Button_Click
	, func(ogg):
		if ogg is PackedByteArray:
			_click_sfx = ogg)


var _click_sfx: PackedByteArray = PackedByteArray()
func _play_click() -> void:
	Game.play_sfx(_click_sfx)


# --menu-screen=title|title-dev: a picture of the title (or its DevTools list) and quit.
# (title-leave: Single Player chosen, pictures during the splash transition, <shot>_35/_75.png)
# (title-loading: Single Player chosen, the picture taken while the loading screen stands)
func _title_shot() -> void:
	# the background comes with the game's files: wait for them (at most 60 s)
	var t0 := Time.get_ticks_msec()
	while (title_bg == null or not title_box.visible) and Time.get_ticks_msec() - t0 < 120000:
		await get_tree().create_timer(0.5).timeout
	if shot_screen == "title-leave":
		# the splash transition half way (and its end): pictures at 0.35 s and 0.75 s
		await get_tree().create_timer(2.0).timeout
		_leave_title()
		for at in [0.35, 0.75]:
			var t1 := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t1 < (0.4 if at < 0.5 else 0.4) * 1000.0:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(shot.get_basename() + "_%02d.png" % int(at * 100))
		print("screenshot: ", shot)
		get_tree().quit()
		return
	if shot_screen == "title-loading":
		await _leave_title()
		while loading_box != null and (loading_box.get_node("Picture") as TextureRect).texture == null:
			await get_tree().create_timer(0.3).timeout
	if shot_screen == "title-options":
		(title_box.get_child(1) as Control).visible = false
		(title_box.get_child(3) as Control).visible = true
	if shot_screen == "title-dev":
		(title_box.get_child(1) as Control).visible = false
		(title_box.get_child(2) as Control).visible = true
	await get_tree().create_timer(2.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot)
	print("screenshot: ", shot)
	if shot_screen == "title":
		# a second picture 20 s on: the sky has moved
		await get_tree().create_timer(20.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot.get_basename() + "_b.png")
	get_tree().quit()


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.045, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	set_anchors_preset(Control.PRESET_FULL_RECT)

	# the title menu
	title_box = VBoxContainer.new()
	title_box.set_anchors_preset(Control.PRESET_CENTER)
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.add_theme_constant_override("separation", _ri("title_gap", 14))
	add_child(title_box)
	var t := Label.new()
	t.text = "SABLEWOOD"
	t.add_theme_font_size_override("font_size", Rules.whole("menu.title_font", 64))
	t.add_theme_color_override("font_color", Color(0.78, 0.18, 0.12))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_box.add_child(t)
	# the modes: DevTools (the viewers, the data browser with its exports; import to come), Single Player (the character
	# select and creation), Adventure Mode (to come), Exit
	var modes := VBoxContainer.new()
	modes.add_theme_constant_override("separation", _ri("title_gap", 14))
	title_box.add_child(modes)
	var dev := VBoxContainer.new()
	dev.add_theme_constant_override("separation", _ri("title_gap", 14))
	dev.visible = false
	title_box.add_child(dev)
	var opts := _build_options(modes)
	title_box.add_child(opts)
	for b in [["DevTools", func():
				modes.visible = false
				dev.visible = true, true],
			["Single Player", _leave_title, true], ["Adventure Mode (TODO)", null, false], ["Opcje", func():
				modes.visible = false
				opts.visible = true, true], ["Exit", func(): get_tree().quit(), true]]:
		var btn := _button(b[0], 26)
		btn.disabled = not b[2]
		if b[1] != null:
			btn.pressed.connect(b[1])
		modes.add_child(btn)
	var god := _button("", 22)
	var god_told := func(): god.text = "Godmode: " + ["wyłączony", "tylko życie (efekty działają)", "pełny (życie, efekty, sprzęt)"][clampi(Rules.whole("fight.godmode", 0), 0, 2)]
	god_told.call()
	god.pressed.connect(func():
		Rules.put("fight.godmode", (clampi(Rules.whole("fight.godmode", 0), 0, 2) + 1) % 3)
		god_told.call())
	dev.add_child(god)
	for b in [["Przeglądarka modeli", func(): get_tree().change_scene_to_file("res://viewer/models.tscn"), true],
			["Przeglądarka scen", func(): get_tree().change_scene_to_file("res://viewer/scenes.tscn"), true],
			["Dane gry i eksport", func(): get_tree().change_scene_to_file("res://viewer/browser.tscn"), true],
			["Przebieralnia", func(): get_tree().change_scene_to_file("res://viewer/wardrobe.tscn"), true],
			["Stajnia", func(): get_tree().change_scene_to_file("res://viewer/mounts.tscn"), true],
			["Mody", func(): get_tree().change_scene_to_file("res://viewer/mods_screen.tscn"), true],
			["Reguły własne", func(): get_tree().change_scene_to_file("res://viewer/rules_screen.tscn"), true],
			["Import (TODO)", null, false], ["Wróć", func():
				dev.visible = false
				modes.visible = true, true]]:
		var btn := _button(b[0], 22)
		btn.disabled = not b[2]
		if b[1] != null:
			btn.pressed.connect(b[1])
		dev.add_child(btn)
	title_box.position -= title_box.get_combined_minimum_size() / 2

	# the class choice: classes on the left, the hero in the middle, play at the bottom right
	select_box = Control.new()
	select_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	select_box.visible = false
	add_child(select_box)
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.set_anchors_preset(Control.PRESET_FULL_RECT)
	select_box.add_child(vpc)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	vpc.add_child(viewport)
	_build_stage()
	var left := VBoxContainer.new()
	own_list = left
	left.position = Vector2(_r("class_list_x", 40), _r("class_list_y", 120))
	left.add_theme_constant_override("separation", _ri("class_list_gap", 8))
	select_box.add_child(left)
	var head := Label.new()
	head.text = "Wybierz klasę"
	head.add_theme_font_size_override("font_size", Rules.whole("menu.head_font", 30))
	head.add_theme_color_override("font_color", Color(0.85, 0.75, 0.55))
	left.add_child(head)
	for i in CLASSES.size():
		var btn := _button(CLASSES[i].name, 22)
		btn.toggle_mode = true
		btn.pressed.connect(func(): _show_class(i))
		left.add_child(btn)
		class_buttons.append(btn)
	hero_custom = HeroCustom.new()
	hero_custom.changed.connect(func(): _set_heroes(hero_specs))
	hero_custom.tab_changed.connect(_show_tab)
	hero_custom.start_game.connect(_start_new)
	var g := _button("Płeć", 18)
	g.pressed.connect(func():
		female = not female
		_show_class(choice))
	left.add_child(g)
	var back := _button("Wstecz", 18)
	back.pressed.connect(func():
		select_box.visible = false
		title_box.visible = true)
	left.add_child(back)
	play_button = _button("Graj", 30)
	play_button.anchor_left = 1.0
	play_button.anchor_top = 1.0
	play_button.anchor_right = 1.0
	play_button.anchor_bottom = 1.0
	play_button.offset_left = -220
	play_button.offset_top = -100
	play_button.offset_right = -40
	play_button.offset_bottom = -40
	play_button.pressed.connect(_play)
	select_box.add_child(play_button)
	hsel = HeroSelect.new()
	hsel.visible = false
	hsel.create.connect(func(): _show_class(choice))
	hsel.chosen.connect(_show_hero)
	hsel.play.connect(func(i):
		_show_hero(i)
		_play_slot = String(shown_hero.get("slot", ""))
		_play())
	hsel.delete.connect(func(i):
		var gone: Dictionary = hsel.heroes[i]
		hsel.heroes.remove_at(i)
		if gone.has("slot"):
			SaveGame.delete(String(gone.slot))
		else:
			HeroSelect.save_heroes(hsel.heroes)
		hsel.refresh()
		_show_hero(hsel.current))
	select_box.add_child(hsel)
	resized.connect(_fit_dialog)

	status = Label.new()
	status.anchor_top = 1.0
	status.anchor_bottom = 1.0
	status.offset_left = 40
	status.offset_top = -40
	status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	# the start screen, over everything but the status line: the title shows once all is read
	boot = ColorRect.new()
	(boot as ColorRect).color = Color.BLACK
	boot.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(boot)
	title_box.visible = false
	add_child(status)


# Options: the texts' language (the game's files hold 14) and the texture sizes (Auto: the
# machine check's). Kept in user://settings.cfg; a new language opens the menu again in it.
# ours: a layout number of the hand-built screens, by its rule's name (rules "menu.<name>")
static func _r(n: String, v: float) -> float:
	return Rules.num("menu." + n, v)
static func _ri(n: String, v: int) -> int:
	return Rules.whole("menu." + n, v)
# A number of the game's character creation dialog (record CC_DIALOG).
func _cc_rec(widget: String, field: String, fallback: float) -> float:
	return UiDialog.record_num(Game.storage, CC_DIALOG, widget, field, fallback) if Game.is_open else fallback


func _build_options(modes: Control) -> VBoxContainer:
	var opts := VBoxContainer.new()
	opts.name = "Options"
	opts.add_theme_constant_override("separation", _ri("options_gap", 14))
	opts.visible = false
	var pick := func(label: String, items: Array, current: int) -> OptionButton:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", _ri("options_row_gap", 12))
		var l := Label.new()
		l.text = label
		l.custom_minimum_size = Vector2(_r("options_label_w", 230), 0)
		l.add_theme_font_size_override("font_size", _ri("options_label_font", 22))
		l.add_theme_color_override("font_color", Color(0.92, 0.86, 0.78))
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", _ri("options_outline", 6))
		row.add_child(l)
		var ob := OptionButton.new()
		for it in items:
			ob.add_item(String(it[1]))
		ob.selected = maxi(0, current)
		ob.custom_minimum_size = Vector2(_r("options_control_w", 300), _r("options_button_h", 48))
		ob.add_theme_font_size_override("font_size", _ri("options_button_font", 20))
		row.add_child(ob)
		opts.add_child(row)
		return ob
	var slide := func(label: String, value: float) -> HSlider:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", _ri("options_row_gap", 12))
		var l := Label.new()
		l.text = label
		l.custom_minimum_size = Vector2(_r("options_label_w", 230), 0)
		l.add_theme_font_size_override("font_size", _ri("options_label_font", 22))
		l.add_theme_color_override("font_color", Color(0.92, 0.86, 0.78))
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", _ri("options_outline", 6))
		row.add_child(l)
		var hs := HSlider.new()
		hs.min_value = -40.0
		hs.max_value = 12.0
		hs.step = 1.0
		hs.value = value
		hs.custom_minimum_size = Vector2(_r("options_control_w", 300), _r("options_slider_h", 40))
		row.add_child(hs)
		opts.add_child(row)
		return hs
	var codes: Array = Game.LOCALES.map(func(x): return x[0])
	var lang: OptionButton = pick.call("Język tekstów", Game.LOCALES, codes.find(Game.locale.to_lower()))
	var sizes := [[-1, "Auto (wg sprzętu)"], [256, "256"], [512, "512"], [1024, "1024"], [2048, "2048"], [0, "Pełne"]]
	var vals: Array = sizes.map(func(x): return x[0])
	var hero: OptionButton = pick.call("Tekstury postaci", sizes, vals.find(int(Game.settings.get_value("quality", "hero_tex", -1))))
	var scene: OptionButton = pick.call("Tekstury scen", sizes, vals.find(int(Game.settings.get_value("quality", "scene_tex", -1))))
	var screen: OptionButton = pick.call("Ekran (F11)", [[0, "W oknie"], [1, "Pełny ekran"]], 1 if Game.is_fullscreen() else 0)
	var music: HSlider = slide.call("Głośność muzyki", Game.music_volume_db())
	var sfx: HSlider = slide.call("Głośność dźwięków", Game.sfx_volume_db())
	for b in [["Klawisze i kontroler", func():
				var page := UiControls.new()
				page.setup(Game.storage)
				# over the whole screen, in its middle: wider and higher than the title's own column
				var over := ColorRect.new()
				over.color = Color(0.03, 0.03, 0.03, 0.93)
				over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				var middle := CenterContainer.new()
				middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				over.add_child(middle)
				middle.add_child(page)
				add_child(over)
				page.closed.connect(over.queue_free)], ["Zastosuj", func():
				Game.save_setting("quality", "hero_tex", int(vals[hero.selected]))
				Game.save_setting("quality", "scene_tex", int(vals[scene.selected]))
				Game.set_fullscreen(screen.selected == 1)
				Game.set_music_volume_db(music.value)
				Game.set_sfx_volume_db(sfx.value)
				var code: String = codes[lang.selected]
				if code != Game.locale.to_lower():
					Game.save_setting("game", "locale", code)
					Game.locale = code
					if Game.storage != null:
						Game.storage.set_locale(code)
					get_tree().reload_current_scene()
					return
				opts.visible = false
				modes.visible = true], ["Wróć", func():
				opts.visible = false
				modes.visible = true]]:
		var btn := _button(b[0], 22)
		btn.pressed.connect(b[1])
		opts.add_child(btn)
	return opts


func _button(text: String, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(_r("title_button_w", 260), 0)
	b.pressed.connect(_play_click)
	return b


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.06, 0.05, 0.055)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.35, 0.33, 0.32)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	viewport.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, 30, 0)
	key.light_energy = 1.4
	key.shadow_enabled = true
	viewport.add_child(key)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-1.5, 2.5, -2.0)
	rim.light_color = Color(1.0, 0.55, 0.3)
	rim.light_energy = 3.0
	rim.omni_range = 6.0
	viewport.add_child(rim)
	var floor_mesh := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 1.6
	disc.bottom_radius = 1.6
	disc.height = 0.1
	floor_mesh.mesh = disc
	floor_mesh.position = Vector3(0, -0.05, 0)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.16, 0.14, 0.13)
	floor_mesh.material_override = m
	viewport.add_child(floor_mesh)
	stage = Node3D.new()
	viewport.add_child(stage)
	camera = Camera3D.new()
	camera.fov = 35
	viewport.add_child(camera)
	# the hero stands a little right of the middle, the class list is on the left
	camera.look_at_from_position(Vector3(-0.9, 1.3, 5.2), Vector3(-0.9, 1.0, 0))
	camera.current = true


# The class titles from the game's own texts (the locale Game opened with).
func _read_names() -> void:
	class_names = []
	for i in CLASSES.size():
		var t: String = GameText.plain(Game.storage.text(FRONTEND_TEXTS, CLASSES[i].label)) if Game.is_open else ""
		class_names.append(t if t != "" else String(CLASSES[i].name))
		if i < class_buttons.size():
			class_buttons[i].text = class_names[i]


func _title(i: int) -> String:
	return class_names[i] if i < class_names.size() else String(CLASSES[i].name)


# M12: the game's class choice screen over the hero. Its class buttons pick the class, Confirm
# plays, Back returns to the title menu; our gender button stays (the game asks it later).
func _build_dialog() -> void:
	if own_ui or dialog_root != null:
		return
	_build_dialog_main()
	if title_bg != null:
		_style_title()
	_fit_dialog()


var _ui = null
var _ui_frames := 0


# The UI reader, its image frames read once (the start's logo uses it before the dialogs).
func _shared_ui():
	if _ui == null:
		_ui = UiDialog.shared_reader(Game.storage)   # the one reader of the picture frames
		if _ui != null:
			_ui_frames = UiDialog.reader_frames
	return _ui


func _build_dialog_main() -> void:
	var t0 := Time.get_ticks_msec()
	var ui = _shared_ui()
	if ui == null:
		return
	var frames: int = _ui_frames
	dialog = UiDialog.new(Game.storage, ui)
	# before the class dialog: that one starts loading its scene on the worker, and the game's
	# files are read by one thread at a time
	_build_backgrounds()
	for n in DIALOG_HIDDEN:
		dialog.hidden[n] = true
	# our own fixes: the legend's template is in another dialog (ButtonLegend, not followed), so
	# its buttons go to the bottom right in a row
	# (as in the game's pictures: centred on a bar at the bottom); the overview goes under the
	# class name (Class_Info), as the game shows it
	dialog.patch = {"Legend": {"eHorizontalAnchoring": 1, "eVerticalAnchoring": 2, "nRight": 0, "nBottom": 8},
		"Class_Info": {"nWidth": 380, "nHeight": 0},
		"KBM_Stack": {"bHorizontal": 1, "nStackSpacing": 16, "eHorizontalAnchoring": 0, "eVerticalAnchoring": 0},
		# the playstyle text column has no width of its own (the game sizes it to the panel)
		"SkillEntry_Stack": {"nWidth": 360}}
	dialog.on_click = _dialog_click
	dialog_root = dialog.build(CLASS_DIALOG)
	if dialog_root.get_child_count() == 0:
		push_warning("menu: dialog %d not read: %s" % [CLASS_DIALOG, ui.get_error()])
		dialog_root = null
		return
	dialog_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# the legend's bar (from ButtonLegend, not followed): a dark strip with a thin top edge
	var bar := ColorRect.new()
	bar.name = "LegendBar"
	bar.color = Color(0.06, 0.055, 0.055, 0.96)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var edge := ColorRect.new()
	edge.color = Color(0.25, 0.22, 0.2)
	edge.size = Vector2(4000, 2)
	bar.add_child(edge)
	dialog_root.add_child(bar)
	dialog_root.move_child(bar, 0)
	for n in ["Class_Name", "Details_Title"]:
		var l = dialog.nodes.get(n)
		if l is Label:
			l.uppercase = true
	var info = dialog.nodes.get("Class_Info")
	if info is Label:
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.visible = false
	select_box.add_child(dialog_root)
	select_box.move_child(dialog_root, 1)
	own_list.visible = false
	play_button.visible = false
	_build_cc()
	camera.look_at_from_position(Vector3(0, 1.25, 5.6), Vector3(0, 1.0, 0))
	_fit_dialog()
	print("menu: dialog %d, %d frames, %d images missing, %d ms" % [CLASS_DIALOG, frames, dialog.missing_images, Time.get_ticks_msec() - t0])
	_mark_dialog(choice)


# The overlay dialog (479521) for the body type and customization screens. Shown from it: the body
# type's heading (BodyTypeInfo) and its two halves (left: female, right: male), the logo. Our own,
# in its texts: the tabs, the customization panel (hero_custom.gd), the templates, the legend bar and the back button.
func _build_cc() -> void:
	cc = UiDialog.new(Game.storage, dialog.ui)
	for n in CC_HIDDEN:
		cc.hidden[n] = true
	cc_root = cc.build(CC_DIALOG)
	if cc_root.get_child_count() == 0:
		push_warning("menu: dialog %d not read" % CC_DIALOG)
		cc_root = null
		return
	cc_root.visible = false
	select_box.add_child(cc_root)
	for pair in [["BodyTypeFemale_Rotate_DummyWindow_KBM", true], ["BodyTypeMale_Rotate_DummyWindow_KBM", false]]:
		var half: Control = cc.nodes.get(pair[0])
		if half == null:
			continue
		half.mouse_filter = Control.MOUSE_FILTER_STOP
		half.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		half.tooltip_text = _cc_text("BodyTypeA" if pair[1] else "BodyTypeB", "")
		half.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_to_presets(pair[1]))
	var info = cc.nodes.get("Info_Text")
	var font: Font = info.get_theme_font("font") if info is Label else null
	legend_font = font

	# the legend: a dark bar at the bottom, a key and what it does
	var bar := ColorRect.new()
	bar.name = "CcLegendBar"
	bar.color = Color(0.06, 0.055, 0.055, 0.96)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var edge := ColorRect.new()
	edge.color = Color(0.25, 0.22, 0.2)
	edge.size = Vector2(4000, 2)
	bar.add_child(edge)
	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.add_child(center)
	legend_row = HBoxContainer.new()
	legend_row.add_theme_constant_override("separation", _ri("custom_legend_gap", 10))
	center.add_child(legend_row)
	cc_root.add_child(bar)

	# the back button at the top right: a red square with a turn-back arrow
	var back := Button.new()
	back.name = "CcBack"
	back.text = "↶"
	back.size = Vector2(_r("custom_back_px", 52), _r("custom_back_px", 52))
	back.add_theme_font_size_override("font_size", int(_cc_rec("FrontEnd_CharacterCreate_AllTabs_Back_Button", "dwFontSize", 30)))   # the record: 28
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(0.5, 0.07, 0.05)
	bs.border_color = Color(0.25, 0.22, 0.2)
	bs.set_border_width_all(3)
	for st in ["normal", "hover", "pressed", "focus"]:
		back.add_theme_stylebox_override(st, bs)
	back.pressed.connect(_back)
	cc_root.add_child(back)

	# the customization: tabs at the top, the panel on the left
	custom_box = Control.new()
	custom_box.name = "CcCustom"
	custom_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_box.visible = false
	cc_root.add_child(custom_box)
	var tabs := HBoxContainer.new()
	tabs.name = "Tabs"
	tabs.add_theme_constant_override("separation", _ri("custom_tabs_gap", 24))
	custom_box.add_child(tabs)
	var labels := [["Appearance", "Twarz i ciało"], ["Hair", "Włosy"], ["Accessories", "Akcesoria"], ["Finalize", "Finalizuj"]]
	for t in labels.size():
		var b := Button.new()
		b.text = _cc_text(labels[t][0], labels[t][1]).to_upper()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", int(_cc_rec("CharacterCreate_Tab_KBM_Left_Button", "dwFontSize", 24)))
		if font != null:
			b.add_theme_font_override("font", font)
		var on := StyleBoxFlat.new()
		on.bg_color = Color(0.55, 0.08, 0.06)
		on.border_color = Color(0.3, 0.27, 0.25)
		on.set_border_width_all(2)
		on.content_margin_left = _ri("custom_tab_pad", 14)
		on.content_margin_right = _ri("custom_tab_pad", 14)
		var off := StyleBoxFlat.new()
		off.bg_color = Color(0.08, 0.08, 0.09, 0.85)
		off.content_margin_left = _ri("custom_tab_pad", 14)
		off.content_margin_right = _ri("custom_tab_pad", 14)
		b.add_theme_stylebox_override("pressed", on)
		b.add_theme_stylebox_override("hover_pressed", on)
		b.add_theme_stylebox_override("normal", off)
		b.add_theme_stylebox_override("hover", off)
		b.add_theme_color_override("font_color", Color(0.75, 0.72, 0.68))
		b.add_theme_color_override("font_pressed_color", Color(0.96, 0.92, 0.85))
		b.pressed.connect(func(): _show_tab(t))
		tabs.add_child(b)
		custom_tabs.append(b)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.position = Vector2(_r("custom_panel_x", 54), _r("custom_panel_y", 128))
	panel.custom_minimum_size = Vector2(_r("custom_panel_w", 650), _r("custom_panel_h", 960))
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.09, 0.09, 0.1, 0.95)
	ps.border_color = Color(0.3, 0.3, 0.31)
	ps.set_border_width_all(4)
	ps.set_content_margin_all(Rules.whole("menu.custom_panel_pad", 32))
	panel.add_theme_stylebox_override("panel", ps)
	custom_box.add_child(panel)
	hero_custom.texts = _cc_text
	hero_custom.font = font
	hero_custom.image = func(h: int): return cc.image(h) if h != 0 else null
	panel.add_child(hero_custom)
	_build_presets(font)


# The template screen (Character_Presets_Left/Right in the dialog; our own, in its texts): the
# class's eight looks (PlayerClassDefinition tIconicLooks), Finalize, Customize and Back. It
# stands on the side away from the chosen hero.
func _build_presets(font: Font) -> void:
	presets_box = PanelContainer.new()
	presets_box.name = "CcPresets"
	presets_box.visible = false
	presets_box.custom_minimum_size = Vector2(_cc_rec("CharacterCreate_Tab_Appearance_Presets_Title_Container", "nMaxWidth", 560), 0)
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.06, 0.06, 0.07, 0.92)
	ps.border_color = Color(0.3, 0.3, 0.31)
	ps.set_border_width_all(3)
	ps.set_content_margin_all(Rules.whole("menu.presets_panel_pad", 28))
	presets_box.add_theme_stylebox_override("panel", ps)
	cc_root.add_child(presets_box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", _ri("custom_presets_gap", 16))
	presets_box.add_child(col)
	for t in [["Presets", "Szablony", 30], ["CharacterPresetsInfo", "Wybierz szablon:", 22]]:
		var l := Label.new()
		l.text = _cc_text(t[0], t[1])
		l.uppercase = t[2] > 24
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", t[2])
		l.add_theme_color_override("font_color", Color(0.9, 0.86, 0.78))
		if font != null:
			l.add_theme_font_override("font", font)
		col.add_child(l)
	var grid := GridContainer.new()
	grid.name = "Looks"
	grid.columns = _ri("custom_presets_columns", 4)
	grid.add_theme_constant_override("h_separation", _ri("custom_presets_grid_gap", 14))
	grid.add_theme_constant_override("v_separation", _ri("custom_presets_grid_gap", 14))
	var cg := CenterContainer.new()
	cg.add_child(grid)
	col.add_child(cg)
	for b in [["Finalize", "Finalizuj", func(): _to_custom(female, 3)], ["Customize", "Personalizacja", func(): _to_custom(female, 0)],
			["BackButton", "Powrót", _to_body]]:
		var btn := Button.new()
		btn.text = _cc_text(b[0], b[1])
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", _ri("custom_presets_button_font", 26))
		if font != null:
			btn.add_theme_font_override("font", font)
		var s := StyleBoxFlat.new()
		s.bg_color = Color(0.5, 0.07, 0.05)
		s.border_color = Color(0.7, 0.25, 0.2)
		s.set_border_width_all(2)
		s.content_margin_top = _ri("custom_presets_button_pad", 6)
		s.content_margin_bottom = _ri("custom_presets_button_pad", 6)
		for st in ["normal", "hover", "pressed", "focus"]:
			btn.add_theme_stylebox_override(st, s)
		btn.pressed.connect(b[2])
		col.add_child(btn)


var _look := -1
var _rank := 0     # the chosen look's number among its gender's looks (the other gender shows the same)


# The class's looks as tiles: a tile shows its skin and hair colours; a click puts the look on.
func _fill_presets() -> void:
	var grid: GridContainer = presets_box.find_child("Looks", true, false)
	for c in grid.get_children():
		c.queue_free()
	var looks: Array = HeroCustom.read(Game.storage, int(CLASSES[choice].pc)).get("tIconicLooks", {}).get("arCompleteLooks", [])
	for i in looks.size():
		var look: Dictionary = looks[i].get("tIconicLook", {})
		var b := Button.new()
		b.custom_minimum_size = Vector2(_r("custom_preset_w", 110), _r("custom_preset_h", 130))
		b.focus_mode = Control.FOCUS_NONE
		b.text = str(i + 1)
		b.add_theme_font_size_override("font_size", _ri("custom_preset_font", 26))
		var sb := StyleBoxFlat.new()
		var skin_i := int(look.get("nSkinColorChoice", 0))
		var skins: Array = Game.storage.skin_colors(_actor())
		sb.bg_color = skins[skin_i].color if skin_i < skins.size() else Color(0.3, 0.3, 0.3)
		var hc = look.get("snoHairColor")
		sb.border_color = Color(0.8, 0.12, 0.08) if i == _look else Color(0.3, 0.3, 0.31)
		sb.set_border_width_all(4)
		sb.border_width_top = 26
		if hc is Dictionary:
			for h in Game.storage.hair_colors(_actor()):
				if int(h.id) == int(hc.sno) and i != _look:
					sb.border_color = h.color
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, sb)
		b.pressed.connect(func():
			_look = i
			_rank = _gender_looks(choice, bool(int(look.get("nIsFemale", 0)))).find(look)
			hero_custom.apply_look(look)
			_fill_presets()
			_set_heroes(hero_specs))
		grid.add_child(b)


# A customization tab: 0 face and body (skin), 1 hair (hair colour), 3 finalize (play).
func _show_tab(t: int) -> void:
	t = clampi(t, 0, 3)
	for k in custom_tabs.size():
		custom_tabs[k].set_pressed_no_signal(k == t)
	hero_custom.show_tab(t)
	_show_legend()


# The dialog is 1920 x 1200 design pixels: scaled to the window's height, stretched in width.
func _fit_dialog() -> void:
	for pair in _bg_dialogs:
		var kb := size.y / UiDialog.DESIGN.y
		if kb > 0:
			(pair[1] as Control).scale = Vector2(kb, kb)
			(pair[0] as UiDialog).relayout(pair[1], Vector2(size.x / kb, UiDialog.DESIGN.y))
	if title_box != null and title_bg != null:
		title_box.position = Vector2((size.x - title_box.size.x) / 2, size.y * 0.5)
	if dialog_root == null:
		return
	var k := size.y / UiDialog.DESIGN.y
	if k <= 0:
		return
	dialog_root.scale = Vector2(k, k)
	dialog.relayout(dialog_root, Vector2(size.x / k, UiDialog.DESIGN.y))
	var bar: Control = dialog_root.get_node_or_null("LegendBar")
	if bar != null:
		bar.position = Vector2(0, UiDialog.DESIGN.y - _r("custom_bar_h", 60))
		bar.size = Vector2(size.x / k, 60)
	if cc_root != null:
		var w := size.x / k
		cc_root.scale = Vector2(k, k)
		cc.relayout(cc_root, Vector2(w, UiDialog.DESIGN.y))
		var cb: Control = cc_root.get_node("CcLegendBar")
		cb.position = Vector2(0, UiDialog.DESIGN.y - _r("custom_bar_h", 60))
		cb.size = Vector2(w, 60)
		cc_root.get_node("CcBack").position = Vector2(w - _r("custom_back_right", 76), _r("custom_back_top", 24))
		# the logo at the bottom right, as in the game's pictures (its stack's own place covers the hero)
		var logo = cc.nodes.get("LogoContainerStack")
		if logo is Control:
			logo.position = Vector2(w - _r("custom_logo_right", 411), _r("custom_logo_y", 775))
		var tabs: Control = cc_root.get_node("CcCustom/Tabs")
		tabs.size = tabs.get_combined_minimum_size()
		tabs.position = Vector2((w - tabs.size.x) / 2, 28)
		if presets_box != null:
			presets_box.size = presets_box.get_combined_minimum_size()
			presets_box.position = Vector2(w - presets_box.size.x - _r("custom_presets_side", 180) if female else _r("custom_presets_side", 180), (UiDialog.DESIGN.y - presets_box.size.y) / 2)
	if hsel != null and hsel.is_inside_tree():
		hsel.scale = Vector2(k, k)
		hsel.layout(size.x / k)


func _dialog_click(name: String, b: Control) -> void:
	if name == "Confirm":
		_to_body()
		return
	if name == "Back":
		_to_heroes()
		return
	var n: Node = b
	while n != null and n != dialog_root:
		var i := DIALOG_BUTTONS.find(String(n.name))
		if i >= 0:
			_show_class(i)
			return
		n = n.get_parent()


# Shows the chosen class's selection frame, large icon, title and detail icon.
func _mark_dialog(i: int) -> void:
	if dialog_root == null:
		return
	for k in DIALOG_BUTTONS.size():
		var inst: Node = dialog.nodes.get(DIALOG_BUTTONS[k])
		if inst != null:
			var rb := inst.find_child("Class_Button", true, false)
			if rb is Button:
				rb.toggle_mode = true
				rb.set_pressed_no_signal(k == i)
				# the chosen class's ring is red in the game's pictures; its frame is not in this
				# dialog (our own tint of the pressed frame)
				var pb = rb.get_theme_stylebox("pressed")
				if pb is StyleBoxTexture:
					pb.modulate_color = Color(1.0, 0.35, 0.3)
		var big: Control = dialog.nodes.get("Class_Icon_" + DIALOG_ICONS[k])
		if big != null:
			big.visible = k == i
		var det: Control = dialog.nodes.get("ClassDetail_" + DIALOG_DETAILS[k])
		if det != null:
			det.visible = k == i
	var name_label = dialog.nodes.get("Class_Name")
	if name_label is Label:
		name_label.text = _title(i)
	_fill_details(i)
	# the gorge only when the class choice is shown (at the start the dialog is built hidden: its
	# scene would hold the worker for the saved heroes' scenes)
	if screen == "class" and select_box.visible:
		_show_backdrop(int(CLASS_SCENES[i]), BACKDROP_CAMERA)
	_fit_dialog()


# The details panel ("Playstyle"), filled as the game does at run time: the class overview and
# one Class_Skill_Template entry per playstyle, from the FrontEnd texts (<Class>Overview,
# <Class>Playstyle<n>Title and Desc).
func _fill_details(i: int) -> void:
	var cls := String(CLASSES[i].label).trim_suffix("Title")
	var ov = dialog.nodes.get("Class_Info")
	if ov is Label:
		ov.text = UiDialog._plain(Game.storage.text(FRONTEND_TEXTS, cls + "Overview"))
	var stack: Control = dialog.nodes.get("Skills_Stack")
	if stack == null:
		return
	stack.visible = true
	for k in stack.get_children():
		if String(k.name).begins_with("Skill_Entry"):
			k.queue_free()
			stack.remove_child(k)
	for n in range(1, 7):
		var title: String = GameText.plain(Game.storage.text(FRONTEND_TEXTS, "%sPlaystyle%dTitle" % [cls, n]))
		if title == "":
			break
		var e := dialog.instance_template("Class_Skill_Template", "Skill_Entry_%d" % n)
		if e == null:
			break
		for l in e.find_children("Skill_Icon", "", true, false):
			l.visible = false
		for l in e.find_children("Skill_Name", "", true, false):
			l.text = title
			l.uppercase = true
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			l.add_theme_color_override("font_color", Color(0.93, 0.85, 0.66))
		for l in e.find_children("Skill_Info", "", true, false):
			l.text = UiDialog._plain(Game.storage.text(FRONTEND_TEXTS, "%sPlaystyle%dDesc" % [cls, n]))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		stack.add_child(e)


# ---- the 3D view: backdrops and heroes ----

# A scene behind the dialogs, loaded once per scene (it takes 30-40 s on the laptop); `cam` is a
# camera marker in scene space.
func _show_backdrop(id: int, cam: Array, fov := 26.0) -> void:
	backdrop_id = id
	for k in backdrops:
		backdrops[k].visible = k == id
	if backdrops.has(id):
		backdrops[id].backdrop_view(cam, fov)
		_place_heroes()
		return
	_make_backdrop(id, cam, fov)


# A scene read ahead, hidden until shown.
func _prefetch_backdrop(id: int, cam: Array, fov := 26.0) -> void:
	if not backdrops.has(id):
		_make_backdrop(id, cam, fov).visible = false


func _make_backdrop(id: int, cam: Array, fov: float) -> Control:
	var b = load("res://viewer/scenes.tscn").instantiate()
	# not drawn: FrontEnd_CharacterCreate_Clouds_A (582077), cloud cards drawn by a shader we do
	# not have, and UberKit_Cylinder_Str_4m (38590), a level-building shape; as plain models both
	# stand in front of the camera
	b.backdrop = {"scene": id, "camera": cam, "fov": fov, "skip": [582077, 38590]}
	if id == CUSTOM_SCENE:
		# the swamp is thick with green-grey fog in the game's pictures (its weather is not read)
		b.backdrop.fog_color = Color(0.3, 0.32, 0.28)
		b.backdrop.fog_density = 0.09
	b.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.backdrop_ready.connect(func(w: Node3D):
		backdrop_worlds[id] = w
		print("menu: backdrop %d ready" % id)
		_place_heroes())
	backdrops[id] = b
	select_box.add_child(b)
	select_box.move_child(b, 1)
	return b


func _actor() -> int:
	return int(CLASSES[choice].f if female else CLASSES[choice].m)


# The heroes to show: [{"actor", "at" (scene space), "face" (a point they turn to)}]. Each is
# loaded once per actor and colours (on the worker thread, one after another) and placed when
# both it and the backdrop are ready.
func _set_heroes(list: Array) -> void:
	hero_specs = list
	_place_heroes()
	_load_next()


# The look the exporter gets for a hero: the customization's picks; armour on except on the
# customization screen, where E puts it on.
func _style() -> Dictionary:
	if screen == "heroes" and not shown_hero.is_empty():
		var saved: Dictionary = (shown_hero.style as Dictionary).duplicate()
		saved.armour = true
		return saved
	var st: Dictionary = hero_custom.style() if hero_custom.actor >= 0 else \
		{"face": -1, "hair": -1, "beard": -1, "jewelry": -1, "skin": -1, "hair_color": HeroCustom.DEFAULT_HAIR,
				"armour": true}
	if screen != "custom":
		st.armour = true
	return st


func _apply_style(actor: int, st := {}) -> void:
	if st.is_empty():
		st = _style()
	Game.storage.set_skin_color(actor, int(st.skin))
	Game.storage.set_hair_color(int(st.hair_color))
	Game.storage.set_hero_style(int(st.face), int(st.hair), bool(st.armour), int(st.get("beard", -1)), int(st.get("jewelry", -1)))
	_apply_looks(st)


# The eye colour, makeup and markings (record ids, -1 none) for the exporter.
func _apply_looks(st: Dictionary) -> void:
	Game.storage.set_hero_looks(int(st.get("eye", -1)), int(st.get("makeup", -1)), int(st.get("marking", -1)),
			int(st.get("marking_color", -1)))


func _looks_key(st: Dictionary) -> String:
	return "%d:%d:%d:%d" % [int(st.get("eye", -1)), int(st.get("makeup", -1)), int(st.get("marking", -1)),
			int(st.get("marking_color", -1))]


# A hero's look: its own ("style" in its entry) or the screen's.
func _spec_style(h: Dictionary) -> Dictionary:
	return h.style if h.has("style") else _style()


# The class's looks for a gender, in the game's order.
func _gender_looks(cls: int, fem: bool) -> Array:
	var out := []
	for e in HeroCustom.read(Game.storage, int(CLASSES[cls].pc)).get("tIconicLooks", {}).get("arCompleteLooks", []):
		var look: Dictionary = e.get("tIconicLook", {})
		if bool(int(look.get("nIsFemale", 0))) == fem:
			out.append(look)
	return out


# The class's look number `rank` (default the one chosen, _rank) for the gender, armour on or off:
# both body types show the same number, the first (as the game starts) until another is chosen.
func _template_style(cls: int, fem: bool, armour := true, rank := -1) -> Dictionary:
	if rank < 0:
		rank = _rank
	var k := "%d:%d:%d" % [cls, int(fem), rank]
	if not _templates.has(k):
		var st := {"face": -1, "hair": -1, "beard": -1, "jewelry": -1, "skin": -1, "hair_color": HeroCustom.DEFAULT_HAIR}
		var looks := _gender_looks(cls, fem)
		if not looks.is_empty():
			st = HeroCustom.look_style(Game.storage, looks[mini(rank, looks.size() - 1)])
		_templates[k] = st
	var out: Dictionary = (_templates[k] as Dictionary).duplicate()
	out.armour = armour
	return out


func _hero_key(actor: int, st := {}) -> String:
	if st.is_empty():
		st = _style()
	return "%d:%d:%d:%d:%d:%d:%d:%d:%s" % [actor, st.skin, st.hair_color, st.face, st.hair, int(st.armour), int(st.get("beard", -1)),
			int(st.get("jewelry", -1)), _looks_key(st)]


# What a part's materials take from the choices, by their shaders as the exporter reads them
# (model_export.cpp draw_material): hero_opaque_skin / hero_opaque_alphatest_skin the skin
# colour, makeup and markings; hero_eye the eye colour; *hair* the hair colour (these two in any
# case, as the exporter matches them). (On the worker.)
func _part_uses_of(app: int) -> Dictionary:
	if not _part_uses.has(app):
		var u := {"skin": false, "eye": false, "hair": false}
		for id in MatRead.appearance_materials(Game.storage, app):
			var r = JSON.parse_string(Game.storage.record_json(id))
			if not (r is Dictionary) or not r.has("tUberMaterial"):
				continue
			var sh := MatRead._shader_name(r)
			if sh.contains("hero_opaque_skin") or sh.contains("hero_opaque_alphatest_skin"):
				u.skin = true
			if sh.to_lower().contains("hero_eye"):
				u.eye = true
			if sh.to_lower().contains("hair"):
				u.hair = true
		_part_uses[app] = u
	return _part_uses[app]


# A part's GLB key: its appearance, the texture size, and only the choices it takes.
func _part_key(app: int, actor: int, st: Dictionary, tex: int) -> String:
	var u := _part_uses_of(app)
	var k := "%d:%d" % [app, tex]
	if u.skin:
		k += ":s%d.%d.%d.%d.%d" % [actor, int(st.skin), int(st.get("makeup", -1)), int(st.get("marking", -1)), int(st.get("marking_color", -1))]
	if u.eye:
		k += ":e%d" % int(st.get("eye", -1))
	if u.hair:
		k += ":h%d" % int(st.hair_color)
	return k


func _load_next() -> void:
	if loading or not (Game.is_open and Game.has_definitions):
		return
	if _scenes_later and _class_keys.all(func(k): return hero_cache.has(k)):
		_scenes_later = false
		_queue_scenes()
	var shown := hero_specs.size()
	var all := hero_specs + preload_specs
	for i in all.size():
		var h: Dictionary = all[i]
		var actor: int = h.actor
		var hst := _spec_style(h)
		var key := _hero_key(actor, hst)
		if hero_cache.has(key):
			continue
		if i >= shown and _scenes_pending():
			# scenes first: the worker takes one task at a time and a scene that waits for it
			# would wait behind every hero read ahead
			get_tree().create_timer(1.0).timeout.connect(_load_next)
			return
		_apply_style(actor, hst)  # the exporter's skin, hair, face and armour for this actor
		loading = true
		var t0 := Time.get_ticks_msec()
		if i < shown:
			status.text = "Wczytuję: %s…" % _title(choice)
		var tex := Game.hero_texture_size()
		var started := Game.run(func():
			# (on the worker; _glb_cache and _clip_cache are touched only here, one task at a time)
			var info: Dictionary = Game.storage.actor_animations(actor)
			var parts: Array = info.get("hero_parts", [])
			var keys: Dictionary = info.get("animations", {})
			if not _clip_cache.has(actor):
				var clip := {}
				for k in POSE_KEYS:
					if keys.has(k):
						clip = Game.storage.animation_clip(int(keys[k]), int(info.get("appearance", -1)))
						if not clip.is_empty():
							break
				_clip_cache[actor] = clip
			# each part once per texture size and the choices its own materials take (_part_key):
			# a new skin colour exports again only the parts with skin, a hair colour only the hair
			Game.storage.set_texture_max_size(tex)
			var glbs := []
			var pkeys := []
			for p in parts:
				var app := int(p.appearance)
				var gk := _part_key(app, actor, hst, tex)
				if not _glb_cache.has(gk):
					_glb_cache[gk] = Game.glb_cached("h_" + gk, func(): return Game.storage.model_glb(app, 0, 0))
				glbs.append(_glb_cache[gk])
				pkeys.append(gk)
			Game.storage.set_texture_max_size(0)
			info["cloth_parts"] = HeroBody.load_cloth(Game.storage, parts, HeroBody.FINE)
			return [info, glbs, _clip_cache[actor], pkeys],
			func(r):
				loading = false
				hero_cache[key] = r
				print("menu: actor %d, %d parts, pose %s, skin %d (%d stand-ins), %d ms" % [actor,
					(r[0].get("hero_parts", []) as Array).size(), "yes" if not (r[2] as Dictionary).is_empty() else "no",
					int(r[0].get("skin_carrier", -1)), (r[0].get("skin_stand_ins", []) as Array).size(), Time.get_ticks_msec() - t0])
				if i < shown:
					status.text = _title(choice)
				_place_heroes()
				_load_next())
		if not started:
			# the worker is busy (a backdrop scene is loading): try again shortly
			loading = false
			get_tree().create_timer(0.5).timeout.connect(_load_next)
		return
	if shot != "" and not shot_taken:
		shot_taken = true
		_take_shot()


# The heroes in the shown backdrop (scene space, Z up), else the first on our own stage.
func _place_heroes() -> void:
	# a hero already standing where it should, as it should, stays (no new body, no new pose)
	var old := {}
	var extra := []
	for n in hero_nodes:
		var pid0: String = n.get_meta("pid", "")
		if old.has(pid0) or not is_instance_valid(n):
			extra.append(n)
		else:
			old[pid0] = n
	hero_nodes = []
	var w: Node3D = backdrop_worlds.get(backdrop_id) if dialog_root != null else null
	for h in hero_specs:
		var key := _hero_key(int(h.actor), _spec_style(h))
		var r = hero_cache.get(key)
		var spot := "%s|%s|%d" % [h.at, h.face, w.get_instance_id() if w != null else 0]
		if r == null:
			# not read yet: the hero standing there stays as it was until it is
			for opid in old:
				var on: Node3D = old[opid]
				if on.get_meta("spot", "") == spot and int(on.get_meta("actor", -1)) == int(h.actor):
					hero_nodes.append(on)
					old.erase(opid)
					break
			continue
		var pid := "%s|%s" % [key, spot]
		if old.has(pid):
			hero_nodes.append(old[pid])
			old.erase(pid)
			if w == null:
				break
			continue
		# the same hero where it stood, with another choice: only its changed parts are swapped
		var same: Node3D = null
		for opid in old:
			var on: Node3D = old[opid]
			if on.get_meta("spot", "") == spot and int(on.get_meta("actor", -1)) == int(h.actor) and r.size() > 3:
				same = on
				old.erase(opid)
				break
		if same != null:
			_swap_body(same, r)
			same.set_meta("pid", pid)
			hero_nodes.append(same)
			if w == null:
				break
			continue
		var holder := Node3D.new()
		holder.set_meta("pid", pid)
		holder.set_meta("spot", spot)
		holder.set_meta("actor", int(h.actor))
		holder.add_child(HeroBody.assemble(r[1], r[0], r[3] if r.size() > 3 else []))
		if w != null:
			# the GLBs are Y up (glTF) and face +X (10 M1): the hero's yaw about Z towards its
			# point, its Y-up model turned back by the world's turn
			var at: Vector3 = h.at
			var face: Vector3 = h.face
			var yaw := Vector2(face.x - at.x, face.y - at.y).angle()
			holder.transform = Transform3D(Basis(Vector3(0, 0, 1), yaw), at) * w.transform.affine_inverse()
			w.add_child(holder)
			viewport.get_parent().visible = false
		else:
			holder.rotation = Vector3(0, -PI / 2 + 0.35, 0)
			stage.add_child(holder)
			viewport.get_parent().visible = true
		hero_nodes.append(holder)
		_pose(holder, r[2])
		if w == null:
			break
	for n in old.values() + extra:
		if is_instance_valid(n):
			n.queue_free()


# A standing hero's body takes the new parts: the ones whose key is unchanged stay as they are,
# the others are made from their GLBs; the pose goes on from where it was.
func _swap_body(holder: Node3D, r: Array) -> void:
	var old_body := holder.get_node_or_null("HeroBody")
	var reuse := {}
	if old_body != null:
		for c in old_body.get_children():
			if c.has_meta("part_key"):
				reuse[String(c.get_meta("part_key"))] = c
	var at := 0.0
	for pl in holder.find_children("*", "AnimationPlayer", false, false):
		at = (pl as AnimationPlayer).current_animation_position
		holder.remove_child(pl)
		pl.queue_free()
	var body := HeroBody.assemble(r[1], r[0], r[3], reuse)
	if old_body != null:
		holder.remove_child(old_body)
		old_body.queue_free()
	holder.add_child(body)
	_pose(holder, r[2])
	for pl in holder.find_children("*", "AnimationPlayer", false, false):
		(pl as AnimationPlayer).seek(at, true)


func _pose(holder: Node3D, clip: Dictionary) -> void:
	var skels := holder.find_children("*", "Skeleton3D", true, false)
	if clip.is_empty() or skels.is_empty():
		return
	var player := AnimationPlayer.new()
	holder.add_child(player)
	var anim: Animation = ClipAnim.build(clip, holder, skels[0])[0]
	anim.loop_mode = Animation.LOOP_LINEAR
	var lib := AnimationLibrary.new()
	lib.add_animation("pose", anim)
	player.add_animation_library("", lib)
	player.play("pose")


# ---- the screens ----

# --menu-film=<prefix>: a picture every 3 s (<prefix>_00.png …) until the shown screen stands
# (the title, or with --menu-screen=title-loading the character select after its loading
# screen), then two more and quit.
var _film_prefix := ""

var _world_up := false  # Play's world stands


func _film(prefix: String) -> void:
	_film_prefix = prefix
	var after := -1
	for i in 1000:
		if after == 0:
			break
		if after > 0:
			after -= 1
		await get_tree().create_timer(3.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%02d.png" % [prefix, i])
		if shot_play:
			# --menu-play: until the world stands (the loading screen gone)
			if after < 0 and _world_up:
				after = 2
		elif shot_screen == "title-loading" and title_box.visible and boot == null and screen != "heroes" and not hsel_shown():
			_to_heroes()
		elif after < 0 and boot == null and title_box.visible and shot_screen != "title-loading":
			after = 2
		elif after < 0 and screen == "heroes" and loading_box != null and not loading_box.visible:
			after = 2
	get_tree().quit()


func hsel_shown() -> bool:
	return hsel != null and hsel.visible


# The start's logo: the login dialog's logo alone, on black. (LoadingScreen_D4Logo, 367035, has
# no image of its own: its logo comes with a storyboard we do not play.)
# ours (rule menu.boot_min_ms; the loading screen GlobalPortalData.tInitialLoadingInfo.flLoopMinDuration, 3 s): the logo stands at least this long, and the
# loading screen before the character select


# The game's files are open: the logo goes up (static) and is drawn before the slow part, which
# builds the dialogs, the title's background and effects, and reads the loading picture.
func _boot_build() -> void:
	if dialog_root != null or own_ui:
		return
	var ui = _shared_ui()
	if ui != null and boot != null:
		var ld := UiDialog.new(Game.storage, ui)
		for n in LOGIN_HIDDEN + ["ExitButton", "Login_Background"]:
			ld.hidden[n] = true
		var logo := ld.build(LOGIN_DIALOG)
		_quiet(logo)
		boot.add_child(logo)
		_bg_dialogs.append([ld, logo])
		_fit_dialog()
	status.text = "Wczytuję… " + Game.hardware_line()
	_boot_t0 = Time.get_ticks_msec()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if _film_prefix != "":
		get_viewport().get_texture().get_image().save_png(_film_prefix + "_boot.png")
	_build_dialog()
	_read_loading_picture()
	await RenderingServer.frame_post_draw
	while Time.get_ticks_msec() - _boot_t0 < Rules.whole("menu.boot_min_ms", 2500):
		await get_tree().process_frame


# The start ends: the logo fades and the title comes in.
func _end_boot() -> void:
	title_box.visible = true
	if boot == null:
		return
	var b := boot
	boot = null
	_bg_dialogs = _bg_dialogs.filter(func(pair): return not b.is_ancestor_of(pair[1]))
	var tw := create_tween()
	tw.tween_property(b, "modulate:a", 0.0, Rules.num("menu.boot_fade", 0.8))
	tw.tween_callback(b.queue_free)

func _quiet(n: Node) -> void:
	if n is Control:
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_quiet(c)


func _build_backgrounds() -> void:
	var sd := UiDialog.new(Game.storage, dialog.ui)
	for n in SPLASH_HIDDEN:
		sd.hidden[n] = true
	var splash := sd.build(SPLASH_DIALOG)
	_quiet(splash)
	add_child(splash)
	move_child(splash, 1)
	_bg_dialogs.append([sd, splash])
	splash_dlg = sd
	var d := UiDialog.new(Game.storage, dialog.ui)
	for n in LOGIN_HIDDEN:
		d.hidden[n] = true
	title_bg = d.build(LOGIN_DIALOG)
	# its Exit button is the game's look for ours (built, read, then hidden)
	var eb = d.nodes.get("ExitButton")
	if eb is Button:
		_game_button = eb
		eb.visible = false
	# the splash's VFX windows: no image, only a material each (vfx_ui_glow), drawn by our shader
	for n in SPLASH_VFX:
		var w = sd.nodes.get(n)
		if w is Control:
			var cr := UiGlow.make(Game.storage, int(SPLASH_VFX[n]))
			if cr != null:
				var tune: Dictionary = SPLASH_VFX_TUNE.get(n, {})
				for k in tune:
					(cr.material as ShaderMaterial).set_shader_parameter(k, tune[k])
				(w as Control).add_child(cr)
	_quiet(title_bg)
	add_child(title_bg)
	move_child(title_bg, 2)
	# both stand only behind the title
	var follow := func():
		# back on the title: the splash from its rest (the transition left its layers faded out),
		# then its intro again
		if title_box.visible and sd.player != null:
			sd.player.restore()
		title_bg.visible = title_box.visible
		splash.visible = title_box.visible
	title_box.visibility_changed.connect(follow)
	follow.call()
	_bg_dialogs.append([d, title_bg])
	# the loading screen
	loading_box = Control.new()
	loading_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading_box.visible = false
	loading_box.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(loading_box)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	loading_box.add_child(black)
	var pic := TextureRect.new()
	pic.name = "Picture"
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	loading_box.add_child(pic)
	var ld := UiDialog.new(Game.storage, dialog.ui)
	for n in LOADING_HIDDEN:
		ld.hidden[n] = true
	var lroot := ld.build(LOADING_DIALOG)
	_quiet(lroot)
	loading_box.add_child(lroot)
	_bg_dialogs.append([ld, lroot])


# The title over the login background: the logo stands for our name; the modes under it, in
# the game's red.
func _style_title() -> void:
	(title_box.get_child(0) as Control).visible = false
	for box in [title_box.get_child(1), title_box.get_child(2), title_box.get_child(3)]:
		for b in box.get_children():
			if b is Button:
				_red_button(b as Button)
			else:
				for c in b.get_children():
					if c is Label and _game_button != null:
						(c as Label).add_theme_font_override("font", _game_button.get_theme_font("font"))
					if c is OptionButton:
						_red_button(c as Button)
						c.custom_minimum_size = Vector2(_r("title_dev_w", 320), _r("title_dev_h", 52))
	title_box.size = title_box.get_combined_minimum_size()


func _red_button(b: Button) -> void:
	if _game_button != null:
		b.custom_minimum_size = Vector2(_r("title_mode_w", 420), _r("title_mode_h", 58))
		var ids: Array = BTN_LARGE_FRAMED
		for i in 4:
			var sb := _bg_dialogs[1][0].tiled_stylebox(int(ids[i])) as StyleBoxTexture
			if sb == null:
				continue
			sb.content_margin_left = _ri("title_mode_pad_x", 24); sb.content_margin_right = _ri("title_mode_pad_x", 24)
			sb.content_margin_top = _ri("title_mode_pad_y", 2); sb.content_margin_bottom = _ri("title_mode_pad_y", 2)
			for st in [["normal", "focus"], ["hover"], ["pressed", "hover_pressed"], ["disabled"]][i]:
				b.add_theme_stylebox_override(st, sb)
		b.add_theme_font_override("font", _game_button.get_theme_font("font"))
		b.add_theme_font_size_override("font_size", _game_button.get_theme_font_size("font_size"))
		for c in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(c, _game_button.get_theme_color(c))
		b.add_theme_color_override("font_disabled_color", Color(0.5, 0.46, 0.42))
		b.focus_mode = Control.FOCUS_NONE
		if not (b is OptionButton):
			b.text = b.text.to_upper()
		return
	b.custom_minimum_size = Vector2(_r("title_game_w", 380), _r("title_game_h", 56))
	var on := StyleBoxFlat.new()
	on.bg_color = Color(0.45, 0.07, 0.05, 0.95)
	on.border_color = Color(0.72, 0.3, 0.25)
	on.set_border_width_all(2)
	var off := on.duplicate() as StyleBoxFlat
	off.bg_color = Color(0.16, 0.12, 0.11, 0.9)
	off.border_color = Color(0.35, 0.3, 0.28)
	var hover := on.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.6, 0.1, 0.07, 0.95)
	for st in ["normal", "focus"]:
		b.add_theme_stylebox_override(st, on)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("disabled", off)
	b.add_theme_color_override("font_color", Color(0.95, 0.9, 0.82))
	b.add_theme_color_override("font_disabled_color", Color(0.55, 0.5, 0.47))
	var f = cc.nodes.get("Info_Text") if cc != null else null
	if f is Label:
		b.add_theme_font_override("font", f.get_theme_font("font"))


# The loading screen: shown at once, its picture read the first time; gone once the select
# scene and its heroes stand.
func _show_loading() -> void:
	if loading_box == null:
		return
	loading_box.visible = true
	loading_box.modulate.a = 1.0
	_read_loading_picture()
	_loading_tip()
	var t0 := Time.get_ticks_msec()
	await get_tree().create_timer(1.0).timeout
	# no time limit: it goes once all is read, however long that takes on this machine
	while true:
		var done := backdrop_worlds.has(backdrop_id) and hero_nodes.size() >= hero_specs.size()
		for k in _wait_keys:
			done = done and hero_cache.has(k)
		for sc in _wait_scenes:
			done = done and backdrop_worlds.has(sc)
		if (done and Time.get_ticks_msec() - t0 >= Globals.loop_seconds(Game.storage, "tInitialLoadingInfo", 3.0) * 1000.0) or screen != "heroes":
			break
		await get_tree().create_timer(0.3).timeout
	print("menu: heroes shown, %d ms after the loading screen came (%d ms since the start)" % [Time.get_ticks_msec() - t0, Time.get_ticks_msec()])
	var tw := create_tween()
	tw.tween_property(loading_box, "modulate:a", 0.0, Rules.num("loading.fade_out", 0.6))
	tw.tween_callback(func(): loading_box.visible = false)
	# the class choice's scene now; the other scenes once its heroes are read (_load_next): a
	# scene holds the worker some 5 s, and a class clicked meanwhile waited behind it
	_prefetch_backdrop(CLASS_SCENE, BACKDROP_CAMERA)
	_scenes_later = true
	preload_specs.append_array(_later_specs)
	_later_specs = []
	_load_next()


# What Single Player will show, read behind the loading screen. It waits for the saved heroes
# (their looks) and their scenes, or with none saved for the class choice's scene; then, behind the
# list, each class's woman and man in its first look, armour on (class and body type) and off
# (customization), and the creation's scenes.
func _queue_reads() -> void:
	if not (Game.is_open and Game.has_definitions):
		return
	_wait_keys = []
	_wait_scenes = []
	var later := []
	for h in hsel.heroes:
		var cls := int(h["class"])
		var st: Dictionary = (h.style as Dictionary).duplicate()
		st.armour = true
		var actor := int(CLASSES[cls].f if bool(h.female) else CLASSES[cls].m)
		preload_specs.append({"actor": actor, "style": st})
		_wait_keys.append(_hero_key(actor, st))
		var stage: Dictionary = SELECT_STAGES[cls]
		if not _wait_scenes.has(int(stage.scene)):
			_wait_scenes.append(int(stage.scene))
			_prefetch_backdrop(int(stage.scene), stage.cam, rad_to_deg(float(stage.fov)))
	if hsel.heroes.is_empty():
		_wait_scenes.append(CLASS_SCENE)
		_prefetch_backdrop(CLASS_SCENE, BACKDROP_CAMERA)
		# with no hero the class choice comes next: its hero stands when the loading screen goes
		_wait_keys.append(_hero_key(int(CLASSES[choice].f if female else CLASSES[choice].m), _template_style(choice, female, true, 0)))
	else:
		# the class choice's scene, read behind the saved heroes' (not waited for: the list comes first)
		_prefetch_backdrop(CLASS_SCENE, BACKDROP_CAMERA)
	# in the order they are asked for: the class choice's heroes (its body type, the shown class
	# first), then the other body type (the body type screen), then without armour (the
	# customization)
	_class_keys = []
	for pass_ in [[female, true], [not female, true], [female, false], [not female, false]]:
		for c in CLASSES.size():
			var cls := (choice + c) % CLASSES.size()
			var fem: bool = pass_[0]
			var actor := int(CLASSES[cls].f if fem else CLASSES[cls].m)
			var st := _template_style(cls, fem, pass_[1], 0)
			later.append({"actor": actor, "style": st})
			if pass_ == [female, true]:
				_class_keys.append(_hero_key(actor, st))
	# read straight after the saved heroes, behind the loading screen too (its scenes go first)
	preload_specs.append_array(later)
	_later_specs = []
	_load_next()


# A scene someone waits for (the loading screen's, the one shown, or the class choice's once asked
# for) is not read yet; other scenes read ahead share the worker with the heroes read ahead.
func _scenes_pending() -> bool:
	# the class choice's scene too: its heroes, read ahead, stand nowhere else
	for k in _wait_scenes + [backdrop_id, CLASS_SCENE]:
		if backdrops.has(k) and not backdrop_worlds.has(k):
			return true
	return false


# The creation's scenes, read once the loading screen is gone (one after another on the worker).
func _queue_scenes() -> void:
	_prefetch_backdrop(CLASS_SCENE, BACKDROP_CAMERA)
	_prefetch_backdrop(CUSTOM_SCENE, BACKDROP_CAMERA)
	for cls in CLASS_STAGES:
		_prefetch_backdrop(int(CLASS_STAGES[cls].scene), BODY_CAM_X)


# The loading picture, read once (at the start, so Single Player shows it at once).
# A new tip on the loading screen each time it shows (UiDialog.random_tip).
func _loading_tip() -> void:
	for pair in _bg_dialogs:
		if (pair[0] as UiDialog).dialog.get("id", -1) == LOADING_DIALOG:
			(pair[0] as UiDialog).random_tip()
			(pair[0] as UiDialog).relayout(pair[1], (pair[1] as Control).size)


func _read_loading_picture() -> void:
	if loading_box == null:
		return
	var pic: TextureRect = loading_box.get_node("Picture")
	if pic.texture != null:
		return
	var pid := LoadingPictures.pick(Game.storage)
	if pid < 0:
		return
	var img := Game.picture(Game.storage, pid, 1)
	if img != null:
		pic.texture = ImageTexture.create_from_image(img)
		# our moving water, crack and mist were placed on the gates picture only (HYPOTHESIS:
		# the game has no effects for loading pictures): the other pictures stay still
		if pid == LOADING_FX_PICTURE:
			pic.material = UiGlow.loading_fx(Game.storage, float(img.get_width()) / float(img.get_height()))

# Single Player from the title: the game's splash transition first (X2_FrontEndSplash_Transition,
# 0.8 s: the layers darken from the front back and fade out), then the character select. Our own:
# the title's buttons fade with it.
func _leave_title() -> void:
	if _leaving:
		return
	if splash_dlg == null or not splash_dlg.play_storyboard("X2_FrontEndSplash_Transition"):
		_to_heroes()
		return
	_leaving = true
	var modes := title_box.get_child(1) as Control
	modes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween()
	tw.tween_property(modes, "modulate:a", 0.0, Rules.num("menu.modes_fade", 0.4))
	var t0 := Time.get_ticks_msec()
	while splash_dlg.player.is_playing() and Time.get_ticks_msec() - t0 < Rules.whole("menu.splash_wait_ms", 3000):
		if not splash_dlg.player.running.any(func(r): return r.sno == SPLASH_TRANSITION):
			break
		await get_tree().process_frame
	modes.modulate.a = 1.0
	_leaving = false
	_to_heroes()


# The character select: our own heroes (the game's are on its servers), the chosen one in its
# class's select scene. With none, the class choice's scene stays behind the list.
func _to_heroes() -> void:
	title_box.visible = false
	select_box.visible = true
	screen = "heroes"
	if hsel.texts.is_valid() == false:
		hsel.texts = func(list: int, label: String, fallback: String) -> String:
			var t: String = Game.storage.text(list, label) if Game.is_open else ""
			return UiDialog._plain(t) if t != "" else fallback
		hsel.class_name_of = _class_name
		var lg = cc.nodes.get("X2Logo") if cc != null else null
		if lg is Control:
			hsel.logo = _first_texture(lg)
		var f = cc.nodes.get("Info_Text") if cc != null else null
		if f is Label:
			hsel.font = f.get_theme_font("font")
	hsel.heroes = _saved_heroes()
	hsel.refresh()
	_queue_reads()
	_show_loading()
	_show_screen()
	_fit_dialog()
	_show_hero(hsel.current)


func _first_texture(n: Node) -> Texture2D:
	if n is TextureRect and (n as TextureRect).texture != null:
		return (n as TextureRect).texture
	for c in n.get_children():
		var t := _first_texture(c)
		if t != null:
			return t
	return null


# The class's name for the gender: the General list's "|5male:female" text.
func _class_name(cls: int, fem: bool) -> String:
	var t: String = Game.storage.text(4118, "PlayerClass" + String(CLASSES[cls].name)) if Game.is_open else ""
	t = GameText.plain(t, {"female": fem})
	return t if t != "" else String(CLASSES[cls].name)


func _show_hero(i: int) -> void:
	if hsel.heroes.is_empty():
		shown_hero = {}
		_show_class_stage()
		return
	shown_hero = hsel.heroes[clampi(i, 0, hsel.heroes.size() - 1)]
	choice = int(shown_hero["class"])
	female = bool(shown_hero.female)
	if not (Game.is_open and Game.has_definitions):
		return
	var st: Dictionary = SELECT_STAGES[choice]
	var cam: Array = st.cam
	# here the angle fits the game's pictures (the whole hero, as there) taken as the height's
	_show_backdrop(int(st.scene), cam, rad_to_deg(float(st.fov)))
	var saved: Dictionary = (shown_hero.style as Dictionary).duplicate()
	saved.armour = true
	_set_heroes([{"actor": _actor(), "at": st.spot, "face": Vector3(cam[0], cam[1], 0), "style": saved}])


# No hero yet: the class choice's gorge, empty.
func _show_class_stage() -> void:
	if Game.is_open and Game.has_definitions:
		_show_backdrop(int(CLASS_SCENES[choice]), BACKDROP_CAMERA)
		_set_heroes([])


# Finalize's Start: the new hero gets its saved game (save_game.gd: user://saves/), then plays.
func _start_new() -> void:
	_play_slot = SaveGame.create(hero_custom.to_save())
	if _play_slot == "":
		print("menu: the new hero's game cannot be kept: ", SaveGame.last_error)
	_play()


# The character list: the saved games, each in the shape hero_select.gd shows ("class": the place
# in CLASSES of the saved actor's class). The list kept before (user://heroes.json) is taken over
# once; --menu-heroes=<file> (pictures) still shows that file's heroes, which have no saved game.
var _play_slot := ""             # the saved game Graj plays ("": none, nothing is kept)
func _saved_heroes() -> Array:
	if HeroSelect.save_path != "user://heroes.json":
		return HeroSelect.load_heroes()
	SaveGame.import_heroes(HeroSelect.save_path)
	var out := []
	for h in SaveGame.list():
		for i in CLASSES.size():
			if int(h.actor) == int(CLASSES[i].m) or int(h.actor) == int(CLASSES[i].f):
				h["class"] = i
				h["female"] = int(h.actor) == int(CLASSES[i].f)
				h["style"] = HeroCustom.style_of(h)
				out.append(h)
	return out

func _to_select() -> void:
	title_box.visible = false
	select_box.visible = true
	if Game.is_open and Game.has_definitions:
		_show_class(choice)


# The class choice: the chosen class's hero on the hero spot of the X2 gorge.
func _show_class(i: int) -> void:
	if i != choice:
		_rank = 0
	choice = i
	screen = "class"
	for k in class_buttons.size():
		class_buttons[k].button_pressed = k == i
	_show_screen()
	_mark_dialog(i)
	if not (Game.is_open and Game.has_definitions):
		return
	var face := Vector3(BACKDROP_CAMERA[0], BACKDROP_CAMERA[1], 0)
	_set_heroes([{"actor": _actor(), "at": HERO_SPOT, "face": face, "style": _template_style(i, female)}])


# The customization scene's place for the class: its class marker set in the master set (665089)
# on the Game layer; the heroes stand at the set's origin (our reading).
func _custom_place(i: int) -> Dictionary:
	var c: Array = CUSTOM_CAMS[i]
	var mq := Quaternion(CUSTOM_MASTER[3], CUSTOM_MASTER[4], CUSTOM_MASTER[5], CUSTOM_MASTER[6]).normalized()
	var sq := (mq * Quaternion(0, 0, c[0][0], c[0][1]).normalized()).normalized()
	var origin := Vector3(CUSTOM_MASTER[0], CUSTOM_MASTER[1], CUSTOM_MASTER[2]) + mq * CUSTOM_SET_AT
	var out := {"origin": origin}
	for k in [["body", 1], ["close", 2]]:
		var m: Array = c[k[1]]
		var p: Vector3 = origin + sq * Vector3(m[0], m[1], m[2])
		var q: Quaternion = (sq * Quaternion(m[3], m[4], m[5], m[6]).normalized()).normalized()
		out[k[0]] = [p.x, p.y, p.z, q.x, q.y, q.z, q.w]
	return out


# The body type: the class's female hero on the left, the male on the right, in the swamp. The
# male stands at the set's origin, the female mirrored across the camera's line of sight.
func _to_body() -> void:
	screen = "body"
	_show_screen()
	# the game's fade of the overlay (479521 Storyboard_FadeIn: FadeIn_Medium, started by the screen)
	if cc != null:
		cc.play_storyboard("Storyboard_FadeIn")
	if CLASS_STAGES.has(choice):
		var st: Dictionary = CLASS_STAGES[choice]
		var fc := Vector3(BODY_CAM_X[0], BODY_CAM_X[1], 0)
		_show_backdrop(int(st.scene), BODY_CAM_X)
		_set_heroes([{"actor": int(CLASSES[choice].f), "at": st.f, "face": fc, "style": _template_style(choice, true)},
			{"actor": int(CLASSES[choice].m), "at": st.m, "face": fc, "style": _template_style(choice, false)}])
		return
	var pl := _custom_place(choice)
	var cam: Array = pl.body
	var origin: Vector3 = pl.origin
	var c2 := Vector2(cam[0], cam[1])
	var fwd2 := Vector2(1, 0).rotated(Quaternion(cam[3], cam[4], cam[5], cam[6]).get_euler(EULER_ORDER_XYZ).z)
	var o2 := Vector2(origin.x, origin.y)
	var foot := c2 + fwd2 * (o2 - c2).dot(fwd2)
	var f2 := foot * 2.0 - o2
	var face := Vector3(cam[0], cam[1], 0)
	_show_backdrop(CUSTOM_SCENE, cam)
	_set_heroes([{"actor": int(CLASSES[choice].f), "at": Vector3(f2.x, f2.y, origin.z), "face": face, "style": _template_style(choice, true)},
		{"actor": int(CLASSES[choice].m), "at": origin, "face": face, "style": _template_style(choice, false)}])


# The templates: the body type screen with the chosen hero alone and the looks on the other side.
func _to_presets(is_female: bool) -> void:
	female = is_female
	_setup_custom()
	_to_body()
	screen = "presets"
	_show_screen()
	_fill_presets()
	_fit_dialog()
	# the templates change the look: the hero follows the panel's (no fixed look)
	var one := hero_specs.filter(func(h): return int(h.actor) == _actor()).map(func(h):
		var c: Dictionary = h.duplicate()
		c.erase("style")
		return c)
	_set_heroes(one)


func _stage_scene() -> int:
	return int(CLASS_STAGES[choice].scene) if CLASS_STAGES.has(choice) else CUSTOM_SCENE


# The option lists for the chosen class and body type (kept while they stay the same).
func _setup_custom() -> void:
	if hero_custom.actor != _actor():
		hero_custom.setup(Game.storage, choice, _actor(), female)
		var pc := HeroCustom.read(Game.storage, int(CLASSES[choice].pc))
		hero_custom.name_lists = [int(pc.get("snoNamesMale", {}).get("sno", -1)), int(pc.get("snoNamesFemale", {}).get("sno", -1))]
		# the game starts from the class's first look for the body type; the other body type
		# takes the same look number (not the last one's picks, which index other lists)
		for kind in ["face", "hair_style", "facial", "eye", "makeup", "jewelry", "marking", "marking_color"]:
			hero_custom.picks[kind] = 0
		_look = -1
		var mine := _gender_looks(choice, female)
		if not mine.is_empty():
			var look: Dictionary = mine[mini(_rank, mine.size() - 1)]
			var looks: Array = pc.get("tIconicLooks", {}).get("arCompleteLooks", [])
			for i in looks.size():
				if looks[i].get("tIconicLook", {}) == look:
					_look = i
			hero_custom.apply_look(look)


# The customization: the chosen hero alone, close up, the tabs and the panel on the left.
func _to_custom(is_female: bool, tab := 0) -> void:
	female = is_female
	_setup_custom()
	for k in _shot_picks:
		hero_custom.picks[k] = _shot_picks[k]
	screen = "custom"
	_show_screen()
	_show_tab(tab)
	var cam: Array
	var at: Vector3
	if CLASS_STAGES.has(choice):
		# the marker's height (1.64) puts the face in the picture's middle; the game's pictures
		# show it in the upper third: 0.24 lower (the game's camera paths are not read)
		cam = (CLASS_STAGES[choice].close as Array).duplicate()
		cam[2] -= Rules.num("menu.stage_cam_drop", 0.24)   # ours (rule menu.stage_cam_drop)
		at = CLASS_STAGES[choice].origin
	else:
		var pl := _custom_place(choice)
		cam = pl.close
		at = pl.origin
	# the face: a third of the half-height over the picture's middle (as the pictures show it; the
	# camera looks about level)
	var flat := Vector2(at.x - float(cam[0]), at.y - float(cam[1])).length()
	var face_z: float = float(cam[2]) + 0.33 * tan(deg_to_rad(_stage_fov()) / 2.0) * flat
	_custom_view = {"cam": cam, "at": at, "face_z": face_z}
	_show_backdrop(_stage_scene(), _zoomed_cam(), _stage_fov())
	_set_heroes([{"actor": _actor(), "at": at, "face": Vector3(cam[0], cam[1], 0)}])


# The customization camera moved toward the face by _zoom (up to 80 % of the way): ⇕ Przybliżenie.
func _zoomed_cam() -> Array:
	var cam: Array = (_custom_view.cam as Array).duplicate()
	var at: Vector3 = _custom_view.at
	var from := Vector3(cam[0], cam[1], cam[2])
	var face := Vector3(at.x, at.y, float(_custom_view.face_z))
	var p := from.lerp(face, _zoom * Rules.num("menu.zoom_reach", 0.8))
	cam[0] = p.x
	cam[1] = p.y
	cam[2] = p.z
	return cam


func _set_zoom(z: float) -> void:
	z = clampf(z, 0.0, 1.0)
	if z == _zoom or _custom_view.is_empty():
		return
	_zoom = z
	_show_backdrop(_stage_scene(), _zoomed_cam(), _stage_fov())


func _unhandled_input(e: InputEvent) -> void:
	if screen != "custom" or not select_box.visible:
		return
	var b := e as InputEventMouseButton
	if b != null and b.pressed:
		if b.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(_zoom + Rules.num("menu.zoom_step", 0.1))
		elif b.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(_zoom - Rules.num("menu.zoom_step", 0.1))


# The class scenes' customization camera: aFOV 0.593 (34 degrees), across the picture's width;
# ours is the height's angle. The swamp's cameras keep our 26.
func _stage_fov() -> float:
	if not CLASS_STAGES.has(choice) or size.y <= 0:
		return 26.0
	return rad_to_deg(2.0 * atan(tan(0.593412 / 2.0) * size.y / size.x))


func _back() -> void:
	match screen:
		"custom":
			_to_presets(female)
		"presets":
			_to_body()
		"body":
			_show_class(choice)
		"class":
			_to_heroes()
		_:
			select_box.visible = false
			title_box.visible = true


func _unhandled_key_input(e: InputEvent) -> void:
	if not e.is_pressed() or not select_box.visible or screen == "heroes":
		return
	var k := (e as InputEventKey).keycode
	if k == KEY_ESCAPE:
		_back()
	elif screen == "custom" and k == KEY_E:
		hero_custom.armour = not hero_custom.armour
		_show_legend()
		_set_heroes(hero_specs)
	elif screen == "custom" and k == KEY_R:
		hero_custom.randomize_all()
	elif screen == "custom" and (k == KEY_UP or k == KEY_DOWN):
		_set_zoom(_zoom + Rules.num("menu.zoom_step", 0.1) * (1.0 if k == KEY_UP else -1.0))


# Which of the dialogs and our own controls the screen shows.
func _show_screen() -> void:
	if dialog_root != null:
		dialog_root.visible = screen == "class"
	if hsel != null:
		hsel.visible = screen == "heroes"
	if cc_root != null:
		cc_root.visible = screen != "class" and screen != "heroes"
		for n in ["BodyTypeInfo", "BodyTypeFemale_Rotate_DummyWindow_KBM", "BodyTypeMale_Rotate_DummyWindow_KBM"]:
			var c = cc.nodes.get(n)
			if c != null:
				c.visible = screen == "body"
		var logo = cc.nodes.get("LogoContainerStack")
		if logo != null:
			logo.visible = screen == "custom"
		# the class's expansion: Lord of Hatred for the paladin and the warlock, else Vessel of Hatred
		for pair in [["X1Logo", choice < 6], ["X2Logo", choice >= 6]]:
			var l = cc.nodes.get(pair[0])
			if l != null:
				l.visible = pair[1]
	if presets_box != null:
		presets_box.visible = screen == "presets"
	if custom_box != null:
		custom_box.visible = screen == "custom"
	_show_legend()


# The legend bar: keys and what they do, as in the game's pictures.
func _show_legend() -> void:
	if legend_row == null:
		return
	for c in legend_row.get_children():
		legend_row.remove_child(c)
		c.queue_free()
	var items := []
	match screen:
		"body":
			items = [["ESC", _cc_text("BackToClassSelect", "Powrót do wyboru klasy")]]
		"presets":
			items = [["ESC", _cc_text("BackToBodyType", "Wróć do typu sylwetki")]]
		"custom":
			items = [["⇕", "Przybliżenie"]]
			if hero_custom.tab < 3:
				items += [["E", "Ukryj pancerz" if hero_custom.armour else "Pokaż pancerz"], ["R", "Wygeneruj losowo wszystko"]]
			items.append(["ESC", _cc_text("BackToBodyType", "Wróć do typu sylwetki")])
	for it in items:
		var key := Label.new()
		key.text = it[0]
		var ks := StyleBoxFlat.new()
		ks.bg_color = Color(0.2, 0.2, 0.2)
		ks.set_corner_radius_all(3)
		ks.content_margin_left = _ri("custom_key_pad", 6)
		ks.content_margin_right = _ri("custom_key_pad", 6)
		key.add_theme_stylebox_override("normal", ks)
		key.add_theme_font_size_override("font_size", _ri("custom_key_font", 18))
		var l := Label.new()
		l.text = it[1] + "     "
		l.add_theme_font_size_override("font_size", _ri("custom_legend_font", 24))
		l.add_theme_color_override("font_color", Color(0.85, 0.82, 0.76))
		if legend_font != null:
			key.add_theme_font_override("font", legend_font)
			l.add_theme_font_override("font", legend_font)
		legend_row.add_child(key)
		legend_row.add_child(l)


func _cc_text(label: String, fallback: String) -> String:
	var t: String = Game.storage.text(CC_TEXTS, label) if Game.is_open else ""
	return UiDialog._plain(t) if t != "" else fallback


# A game last played with other mods is played only once the player says so: what a missing mod
# gave the hero may be gone after the next save.
func _ask_mods(what: String) -> void:
	print("menu: other mods than in the saved game: ", what)
	var ask := ConfirmationDialog.new()
	ask.name = "ask_mods"
	ask.title = "Inne mody niż w zapisie"
	ask.dialog_text = what + "\nPo następnym zapisie może zniknąć to, co bohater ma z brakujących modów."
	ask.dialog_autowrap = true
	ask.ok_button_text = "Graj mimo to"
	ask.cancel_button_text = "Wróć"
	ask.confirmed.connect(func():
		ask.queue_free()
		_play(true))
	ask.canceled.connect(ask.queue_free)
	add_child(ask)
	ask.popup_centered(Vector2i(560, 200))


func _play(mods_agreed := false) -> void:
	# the hero's saved game becomes the one in play (prologue.gd continues it where it stood and
	# saves into it); one that cannot be read is not played over
	SaveGame.close()
	if _play_slot != "" and SaveGame.load(_play_slot).is_empty():
		print("menu: the saved game %s cannot be read: %s" % [_play_slot, SaveGame.last_error])
		return
	var other := SaveGame.mods_differ()
	if other != "" and not mods_agreed:
		SaveGame.close()
		_ask_mods(other)
		return
	# the hero in play wears its armour and keeps its look (the exporter's settings stay set)
	var st := _style()
	preload_specs = []  # nothing more is read ahead: the worker is the world's
	hero_specs = []
	Game.storage.set_skin_color(_actor(), int(st.skin))
	Game.storage.set_hair_color(int(st.hair_color))
	Game.storage.set_hero_style(int(st.face), int(st.hair), true, int(st.get("beard", -1)), int(st.get("jewelry", -1)))
	_apply_looks(st)
	# S9: the campaign from its first scene (prologue.gd: the opening cutscene, then the first
	# quest) with the hero chosen here: its actor (class and sex) and the looks set above
	Game.extra_args = PackedStringArray(["--actor=%d" % _actor()])
	# the world is read under the loading screen: the prologue under it, the menu gone once the
	# world stands
	var w = load("res://viewer/prologue.tscn").instantiate()
	w.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(w)
	if loading_box != null:
		_read_loading_picture()
		_loading_tip()
		loading_box.visible = true
		loading_box.modulate.a = 1.0
		move_child(loading_box, -1)
	select_box.visible = false
	title_box.visible = false
	w.world_shown.connect(func():
		_world_up = true
		select_box.queue_free()
		if loading_box != null:
			var tw := create_tween()
			tw.tween_interval(Rules.num("loading.fade_wait", 0.5))
			tw.tween_property(loading_box, "modulate:a", 0.0, Rules.num("loading.fade_out", 0.6))
			tw.tween_callback(func(): loading_box.visible = false), CONNECT_ONE_SHOT)


func _take_shot() -> void:
	# a picture of a later screen: go there; the picture is taken once its heroes are loaded
	if shot_screen == "body" and screen == "class":
		shot_taken = false
		_to_body()
		return
	if shot_screen.begins_with("custom") and screen == "class":
		shot_taken = false
		_to_custom(female, int(shot_screen.trim_prefix("custom")) if shot_screen.length() > 6 else 0)
		return
	if shot_screen == "heroes" and screen == "class":
		shot_taken = false
		_to_heroes()
		return
	if shot_screen == "presets" and screen == "class":
		shot_taken = false
		_to_presets(female)
		return
	await get_tree().create_timer(1.0).timeout
	# wait for the backdrop (at most 120 s)
	var t0 := Time.get_ticks_msec()
	while dialog_root != null and not backdrop_worlds.has(backdrop_id) and Time.get_ticks_msec() - t0 < 120000:
		await get_tree().create_timer(0.5).timeout
	await get_tree().create_timer(1.5).timeout
	for d in [dialog, cc]:
		if d != null and d.player != null:
			print("storyboards %s: %d started, %d sound/effect keys not played" % [d.dialog.get("name", "?"), d.player.started, d.player.skipped])
	if OS.get_cmdline_user_args().has("--menu-dump") and dialog != null:
		_dump(dialog.nodes.get("Details_ScrollBox"), 0)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot)
	print("screenshot: ", shot)
	if shot_play:
		shot = ""
		_play()
	else:
		get_tree().quit()


func _dump(n: Node, d: int) -> void:
	if n == null or n.has_meta("ui_piece"):
		return
	if n is Control:
		var c := n as Control
		print("  ".repeat(d), c.name, " ", c.position, " ", c.size, " vis=", c.visible, (" '" + c.text.left(20) + "'") if c is Label else "")
	for k in n.get_children():
		_dump(k, d + 1)


# --ui-dump=<dialog SNO>: prints a dialog's control tree (names, types, places, texts) and quits.
func _ui_dump(id: int) -> void:
	if not Game.is_open:
		Game.open(Game.game_dir)
		await Game.opened
	var d := UiDialog.new(Game.storage, ClassDB.instantiate("SwUi"))
	d.ui.build_frames(Game.storage)
	var r := d.build(id)
	add_child(r)
	await get_tree().process_frame
	_dump_all(r, 0)
	for t in d.dialog.get("templates", []):
		print("-- template ", t.name)
		var c := d.instance_template(String(t.name))
		r.add_child(c)
		d.relayout(r, UiDialog.DESIGN)
		_dump_all(c, 1)
	get_tree().quit()


func _dump_all(n: Node, d: int) -> void:
	if n.has_meta("ui_piece"):
		return
	if n is Control:
		var c := n as Control
		var s: Dictionary = c.get_meta("ui_style", {})
		print("  ".repeat(d), c.name, " [", s.get("type", ""), "] ", c.position, " ", c.size, "" if c.visible else " HIDDEN",
			(" '" + c.text.left(40) + "'") if (c is Label or c is Button) and c.text != "" else "")
	for k in n.get_children():
		_dump_all(k, d + 1)
