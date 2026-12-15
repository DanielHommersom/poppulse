extends Node
## Dev-only: renders the App Store assets into res://store/.
##   Godot --path . res://tools/store_assets.tscn -- --test-save --fresh --store-shot
## • icon in every iOS size (store/icon/)
## • launch images matching the first frame (store/launch/)
## • screenshots for 6.9" iPhone (1320×2868) and 13" iPad (2064×2752) (store/screenshots/)
## • In-App Purchase review screenshot: the Premium screen (store/iap/)
## Only the store screenshots + IAP screenshot:  … --only=shots  (keep the screen unlocked:
## a locked Mac stops drawing the window and the run waits forever)
## Only screenshot 6 (menu + Daily card, no gameplay):  … --only=shots --shot=daily
## Only the IAP screenshot:  … -- --test-save --fresh --store-shot --only=iap
## The game renders inside an offscreen SubViewport at the exact store size
## while keeping its 720-wide design units (size_2d_override).

const BG_SHADER := preload("res://shaders/background.gdshader")
const ICON_SIZES := [20, 29, 40, 58, 60, 76, 80, 87, 120, 152, 167, 180, 1024]
const DEVICES := {
	"iphone69": Vector2i(1320, 2868),
	"ipad13": Vector2i(2064, 2752),
}

var main: Node


func _ready() -> void:
	for d in ["store/icon", "store/launch", "store/screenshots", "store/iap"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + d))
	if "--only=landscape" in OS.get_cmdline_user_args():
		await _landscape_stages()
		get_tree().quit()
		return
	if "--only=iap" in OS.get_cmdline_user_args():
		await _iap_review()
		get_tree().quit()
		return
	if not "--only=shots" in OS.get_cmdline_user_args():
		await _icon()
		await _launch()
	for dev in DEVICES:
		await _screenshots(dev, DEVICES[dev])
	await _iap_review()
	print("store assets done")
	get_tree().quit()


func _vp(size: Vector2i, design_w := 0.0) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if design_w > 0.0:
		vp.size_2d_override = Vector2i(int(design_w), int(design_w * size.y / size.x))
		vp.size_2d_override_stretch = true
	add_child(vp)
	return vp


func _grab(vp: SubViewport, path: String, no_alpha := true) -> Image:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	if no_alpha:
		img.convert(Image.FORMAT_RGB8)  # App Store icons/screens must be opaque
	img.save_png(path)
	print("saved ", path)
	return img


# --- Icon ------------------------------------------------------------------------

func _icon() -> void:
	var vp := _vp(Vector2i(1024, 1024))
	var bg := ColorRect.new()
	bg.size = Vector2(1024, 1024)
	var mat := ShaderMaterial.new()
	mat.shader = BG_SHADER
	mat.set_shader_parameter("accent", Color(1.0, 0.25, 0.7))
	mat.set_shader_parameter("energy", 1.0)
	mat.set_shader_parameter("grid", 0.0)
	bg.material = mat
	vp.add_child(bg)
	# A 3×3 mini board: one hot target, a pushed-in one, the rest softly lit.
	var root := Node2D.new()
	vp.add_child(root)
	var plate := Panel.new()
	plate.position = Vector2(132, 132)
	plate.size = Vector2(760, 760)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.05, 0.1)
	sb.border_color = Color(0.7, 0.45, 1.0, 0.7)
	sb.set_border_width_all(10)
	sb.set_corner_radius_all(150)
	sb.shadow_color = Color(0.6, 0.25, 1.0, 0.45)
	sb.shadow_size = 60
	sb.anti_aliasing = true
	plate.add_theme_stylebox_override("panel", sb)
	root.add_child(plate)
	for i in 9:
		var b := Bubble.new()
		var c := Color.from_hsv(float(i) / 9.0 * 0.9, 0.8, 1.0)
		b.setup(i, Vector2i(i % 3, i / 3), c)
		root.add_child(b)
		b.position = Vector2(292 + (i % 3) * 220, 292 + (i / 3) * 220)
		b.set_radius(82)
		b.vis_lit = 1.0 if i == 4 else 0.32
		if i == 6:
			b.vis_press = 1.0
	await get_tree().process_frame
	var img := await _grab(vp, "res://store/icon/icon_1024.png")
	for s in ICON_SIZES:
		var small := img.duplicate() as Image
		small.resize(s, s, Image.INTERPOLATE_LANCZOS)
		small.save_png("res://store/icon/icon_%d.png" % s)
	vp.queue_free()


# --- Launch screen ---------------------------------------------------------------

## The first frame of the game is the background shader with no UI yet; the
## launch image is exactly that, so the hand-over is invisible.
func _launch() -> void:
	for spec in [["launch@3x", Vector2i(1290, 2796)], ["launch@2x", Vector2i(828, 1792)]]:
		var vp := _vp(spec[1])
		var bg := ColorRect.new()
		bg.size = Vector2(spec[1])
		var mat := ShaderMaterial.new()
		mat.shader = BG_SHADER
		bg.material = mat
		vp.add_child(bg)
		await _grab(vp, "res://store/launch/%s.png" % spec[0])
		vp.queue_free()


# --- Screenshots -------------------------------------------------------------------

## Headline + line under it, per screen and store language. The screens are the
## real game, played with human timing (no superhuman reaction times).
const SHOTS := ["score", "stages", "reflex", "memory", "party", "daily", "style"]
const CAPTIONS := {
	"en": {
		"score": ["HOW FAST\nARE YOU?", "Pop the bubbles before they fade"],
		"stages": ["300 LEVELS", "12 worlds  ·  3 stars on every level"],
		"reflex": ["TEST YOUR\nREACTION TIME", "Measured in milliseconds"],
		"memory": ["REMEMBER\nTHE PATTERN", "One more step every round"],
		"party": ["PASS & PLAY", "2–4 players, one device"],
		"daily": ["A NEW CHALLENGE\nEVERY DAY", "The same one for every player"],
		"style": ["MAKE IT YOURS", "Themes, bubbles and sounds  ·  some with Premium"],
	},
	"nl": {
		"score": ["HOE SNEL\nBEN JIJ?", "Pop de bubbels voor ze doven"],
		"stages": ["300 LEVELS", "12 werelden  ·  3 sterren per level"],
		"reflex": ["TEST JE\nREACTIETIJD", "Gemeten in milliseconden"],
		"memory": ["ONTHOUD\nHET PATROON", "Elke ronde één stap langer"],
		"party": ["SAMEN SPELEN", "2–4 spelers, één toestel"],
		"daily": ["ELKE DAG EEN\nNIEUWE UITDAGING", "Voor iedereen dezelfde"],
		"style": ["MAAK HEM EIGEN", "Thema's, bubbels en geluiden  ·  deels Premium"],
	},
}
const SHOT_COLOR := {
	"score": Color(1.0, 0.25, 0.7), "stages": Color(1.0, 0.85, 0.3), "reflex": Color(0.25, 0.95, 1.0),
	"memory": Color(0.4, 1.0, 0.55), "party": Color(0.75, 0.45, 1.0), "daily": Color(1.0, 0.7, 0.2), "style": Color(1.0, 0.45, 0.35),
}


func _screenshots(dev: String, size: Vector2i) -> void:
	var vp := _vp(size, 720.0)
	main = load("res://main.tscn").instantiate()
	main.auto_pause = false
	vp.add_child(main)
	main.toast.visible = false  # no achievement pop-ups in store shots
	for f in ["hint_fidget_done", "hint_tap_done"]:
		SaveData.set_flag(f)
	SaveData.section("unlocks").entitlements = {}
	for id in ModeRegistry.ids():  # every device starts as a new player
		SaveData.mode_stats(id).merge({"best": 0, "played": 1, "total": 0, "recent": [], "best_single": 0}, true)
	SaveData.section("stage").stars.clear()
	main._enter_idle()
	await _wait(1.0)
	var raw := {}
	# Daily: the menu with the Daily Challenge card
	for i in [3, 8, 13]:
		main._on_bubble_pressed(main.board.bubbles[i])
	main.hud.set_hint("")  # what a returning player sees
	await _wait(0.15)
	raw.daily = await _image(vp)
	if "--shot=daily" in OS.get_cmdline_user_args():  # just this one, no gameplay needed
		await _compose_all(dev, size, raw)
		vp.queue_free()
		return
	# Score: a human-speed run, late enough for a big combo
	main.hud.menu._on_card("score")
	while not raw.has("score"):  # a hiccup can break the combo: then play again
		main._on_play()
		await _until_playing()
		while main.state == main.GameState.PLAYING and main.mode.combo < 45:
			await _tap_oldest(0.27)
		if main.state == main.GameState.PLAYING:
			await _wait(0.1)
			raw.score = await _image(vp)
		else:
			print("score run: best combo ", main.mode.best_combo, ", fps ", Engine.get_frames_per_second(), " — again")
			await _wait(2.0)
			main._enter_idle()
			await _wait(0.5)
	main.pause()
	await _wait(0.4)
	main.pause_overlay._quit()
	await _wait(0.4)
	# Stages: second (free) world, part of the way in
	for i in range(1, 39):
		SaveData.set_stars(i, 3 if i % 4 else 2)
	main.hud.menu._on_card("stage")
	await _wait(0.3)
	main._on_menu_play()
	await _wait(0.6)
	raw.stages = await _image(vp)
	main.stage_select.close()
	await _wait(0.3)
	# Reflex: results of ten reactions
	main.hud.menu._on_card("reflex")
	main._on_play()
	await _until_playing()
	while main.state == main.GameState.PLAYING:
		var m = main.mode
		if m.phase == m.Phase.LIT and m._lit_usec > 0 and m._target:
			var react := clampf(randfn(0.262, 0.025), 0.21, 0.34)
			await _wait(react)
			if m.phase == m.Phase.LIT and m._target:
				main.board.last_press_usec = m._lit_usec + int(react * 1000000.0)
				main._on_bubble_pressed(m._target)
		await get_tree().process_frame
	await _wait(2.4)
	raw.reflex = await _image(vp)
	main._enter_idle()
	await _wait(0.4)
	# Memory: repeating a pattern of 7, halfway
	main.hud.menu._on_card("memory")
	main._on_play()
	await _until_playing()
	var mm = main.mode
	var done := false
	while not done:
		while mm.phase != mm.Phase.INPUT and main.state == main.GameState.PLAYING:
			await get_tree().process_frame
		if main.state != main.GameState.PLAYING:
			push_error("memory run ended early — run the tool again")
			get_tree().quit(1)
			return
		await _wait(0.3)
		var pat: Array = mm.pattern.duplicate()
		for k in pat.size():
			var b: Bubble = main.board.bubbles[pat[k]]
			b.press_down()
			main._on_bubble_pressed(b)
			if pat.size() >= 7 and k == 4:
				await _wait(0.1)
				raw.memory = await _image(vp)
				done = true
				break
			await _wait(0.16)
			b.release()
			await _wait(0.14)
		while not done and mm.phase == mm.Phase.INPUT:
			await get_tree().process_frame
	main.pause()
	await _wait(0.4)
	main.pause_overlay._quit()
	await _wait(0.4)
	# Pass & Play: four short turns, then the ranking
	await _party()
	raw.party = await _image(vp)
	main.party_ranking.close()
	main._enter_idle()
	await _wait(0.6)
	# Style
	main._open_themes()
	for it in main.theme_picker._items():
		if it.id == "sunset":
			main.theme_picker._select(it)
	main._on_bubble_pressed(main.board.bubbles[9])
	await _wait(0.8)
	raw.style = await _image(vp)
	main.theme_picker.close()
	vp.queue_free()
	await _wait(0.3)
	ThemeManager.apply("neon", true)
	await _compose_all(dev, size, raw)


func _compose_all(dev: String, size: Vector2i, raw: Dictionary) -> void:
	for lang: String in CAPTIONS:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://store/screenshots/" + lang))
		for n in SHOTS.size():
			if raw.has(SHOTS[n]):
				await _compose(dev, size, lang, n, raw[SHOTS[n]])


func _until_playing() -> void:
	while main.state != main.GameState.PLAYING:
		await get_tree().process_frame


func _tap_oldest(react: float) -> void:
	var act: Array = main.mode._active
	if act.is_empty():
		await get_tree().process_frame
		return
	var b: Bubble = act[0]
	await _wait(clampf(randfn(react, 0.03), 0.19, 0.4))
	if b in main.mode._active and main.state == main.GameState.PLAYING:
		main.board.last_press_usec = Time.get_ticks_usec()
		main._on_bubble_pressed(b)


func _party() -> void:
	main.hud.menu._on_card("party")
	await _wait(0.5)
	main._on_menu_play()
	await _wait(0.6)
	var setup = main.party_setup
	setup._mode = "score"
	setup._count = 4
	setup.refresh()
	await _wait(0.4)
	var names := ["Mike", "Sophie", "Sam", "Tom"]
	for i in 4:
		setup._names[i].text = names[i]
	setup._on_start()
	var skill := [0.34, 0.3, 0.26, 0.4]
	for turn in 4:
		while not main.party_pass.is_open():
			await get_tree().process_frame
		await _wait(0.4)
		main.party_pass.close()
		main.party_pass.ready_pressed.emit()
		await _until_playing()
		while main.state == main.GameState.PLAYING and main.mode.elapsed < 22.0:
			await _tap_oldest(skill[turn])
		main.mode.elapsed = main.mode.get_duration() - 0.02
		await _wait(0.5)
	while not main.party_ranking.visible:
		await get_tree().process_frame
	await _wait(2.0)


func _image(vp: SubViewport) -> Image:
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img


## Store image: headline on the game's own background, the screen in a neon frame.
func _compose(dev: String, size: Vector2i, lang: String, n: int, screen: Image) -> void:
	var id: String = SHOTS[n]
	var col: Color = SHOT_COLOR[id]
	var u := size.x / 1320.0 if dev.begins_with("iphone") else size.x / 1650.0
	var vp := _vp(size)
	var bg := ColorRect.new()
	bg.size = Vector2(size)
	var mat := ShaderMaterial.new()
	mat.shader = BG_SHADER
	mat.set_shader_parameter("accent", col)
	mat.set_shader_parameter("energy", 0.9)
	mat.set_shader_parameter("grid", 0.0)
	bg.material = mat
	vp.add_child(bg)
	var top := 640.0 * u
	var h := size.y - top - 60.0 * u
	var w := h * screen.get_width() / screen.get_height()
	var frame := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.BLACK
	sb.border_color = col
	sb.set_border_width_all(int(8 * u))
	sb.set_corner_radius_all(int(84 * u))
	sb.shadow_color = Color(col, 0.45)
	sb.shadow_size = int(60 * u)
	var cb := sb.duplicate() as StyleBoxFlat
	cb.shadow_size = 0
	cb.set_border_width_all(0)
	cb.anti_aliasing = false
	frame.add_theme_stylebox_override("panel", cb)
	frame.position = Vector2((size.x - w) * 0.5, top)
	frame.size = Vector2(w, h)
	frame.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	vp.add_child(frame)
	var glow := Panel.new()  # clip_children also clips the shadow: draw it behind
	var gb := sb.duplicate() as StyleBoxFlat
	glow.add_theme_stylebox_override("panel", gb)
	glow.position = frame.position
	glow.size = frame.size
	vp.add_child(glow)
	vp.move_child(glow, 1)
	var pic := TextureRect.new()
	screen.generate_mipmaps()
	pic.texture = ImageTexture.create_from_image(screen)
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.size = frame.size
	frame.add_child(pic)
	var edge := Panel.new()
	var eb := sb.duplicate() as StyleBoxFlat
	eb.draw_center = false
	eb.shadow_size = 0
	edge.add_theme_stylebox_override("panel", eb)
	edge.position = frame.position
	edge.size = frame.size
	vp.add_child(edge)
	var cap: Array = CAPTIONS[lang][id]
	var lines := str(cap[0]).count("\n") + 1
	var fs := int((148 if lines == 1 else 128) * u)
	var big := UiStyle.label(cap[0], fs, Color.WHITE, true)
	var font := UiStyle.font()
	var ss := int(50 * u)
	var sw := font.get_string_size(cap[1], HORIZONTAL_ALIGNMENT_LEFT, -1, ss).x
	if sw > size.x - 140 * u:
		ss = int(ss * (size.x - 140 * u) / sw)
	var sub := UiStyle.label(cap[1], ss, col.lightened(0.45), false)
	for line in str(cap[0]).split("\n"):  # never wider than the image
		var lw := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if lw > size.x - 120 * u:
			fs = int(fs * (size.x - 120 * u) / lw)
	big.label_settings = big.label_settings.duplicate()
	big.label_settings.font_size = fs
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", int(20 * u))
	box.position = Vector2(0, 70 * u)
	box.size = Vector2(size.x, top - 110 * u)
	box.add_child(big)
	box.add_child(sub)
	vp.add_child(box)
	await get_tree().process_frame
	await _grab(vp, "res://store/screenshots/%s/%s_%d_%s.png" % [lang, dev, n + 1, id])
	vp.queue_free()
	await get_tree().process_frame


# --- Landscape "stages" screenshots (the original 1.0 set) ---------------------------

## Rebuilds the two landscape "stages" store images on their own background art
## (old headline already painted out): new headline + the real level screen in the device.
##   … -- --test-save --fresh --store-shot --only=landscape --bg-dir=store/screenshots/landscape --out-dir=<dir>
const LANDSCAPE := {
	# background, output, screen rect in the art, corner radius, render size, text box, notch
	"iphone": {"bg": "iphone_stages_background.png", "out": "iphone_stages_2556x1179.png", "screen": Rect2(1580, 130, 418, 924), "radius": 62.0,
		"render": Vector2i(1080, 2388), "text": Rect2(330, 330, 1160, 520), "head": 210, "sub": 70, "sub_lines": false, "island": Rect2(1735, 150, 108, 34)},
	"ipad": {"bg": "ipad_stages_background.png", "out": "ipad_stages_2732x2048.png", "screen": Rect2(1426, 228, 1236, 1632), "radius": 40.0,
		"render": Vector2i(1536, 2028), "text": Rect2(130, 520, 1170, 760), "head": 205, "sub": 92, "sub_lines": true, "island": Rect2()},
}


func _landscape_stages() -> void:
	var bg_dir := ""
	var out_dir := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bg-dir="):
			bg_dir = a.get_slice("=", 1)
		elif a.begins_with("--out-dir="):
			out_dir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out_dir)
	for key in LANDSCAPE:
		var spec: Dictionary = LANDSCAPE[key]
		var screen := await _stage_screen(spec.render)
		var bg := Image.load_from_file(bg_dir.path_join(spec.bg))
		var size := bg.get_size()
		var vp := _vp(size)
		var back := TextureRect.new()
		back.texture = ImageTexture.create_from_image(bg)
		back.size = Vector2(size)
		vp.add_child(back)
		var r: Rect2 = spec.screen
		var clip := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color.BLACK
		sb.set_corner_radius_all(int(spec.radius))
		clip.add_theme_stylebox_override("panel", sb)
		clip.position = r.position
		clip.size = r.size
		clip.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
		vp.add_child(clip)
		var pic := TextureRect.new()
		screen.generate_mipmaps()
		pic.texture = ImageTexture.create_from_image(screen)
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.size = r.size
		clip.add_child(pic)
		var island: Rect2 = spec.island
		if island.size != Vector2.ZERO:  # the device's camera cut-out stays on top
			var isl := Panel.new()
			var ib := StyleBoxFlat.new()
			ib.bg_color = Color(0.01, 0.01, 0.015)
			ib.set_corner_radius_all(int(island.size.y * 0.5))
			isl.add_theme_stylebox_override("panel", ib)
			isl.position = island.position
			isl.size = island.size
			vp.add_child(isl)
		_landscape_text(vp, spec)
		await get_tree().process_frame
		await _grab(vp, out_dir.path_join(spec.out))
		vp.queue_free()
		await get_tree().process_frame


func _landscape_text(vp: SubViewport, spec: Dictionary) -> void:
	var box: Rect2 = spec.text
	var v := VBoxContainer.new()
	v.position = box.position
	v.size = box.size
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	vp.add_child(v)
	var font := UiStyle.font()
	var fs: int = spec.head
	for line in ["300 STAGES", "TO MASTER."]:
		var lw := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if lw > box.size.x:
			fs = int(fs * box.size.x / lw)
	for pair in [["300 STAGES", UiStyle.GOLD], ["TO MASTER.", Color.WHITE]]:
		var l := UiStyle.label(pair[0], fs, pair[1], true, HORIZONTAL_ALIGNMENT_LEFT)
		l.label_settings = l.label_settings.duplicate()
		l.label_settings.font_size = fs
		l.label_settings.line_spacing = -fs * 0.12
		v.add_child(l)
	var gap := Control.new()
	gap.custom_minimum_size.y = fs * 0.18
	v.add_child(gap)
	var sub := "12 worlds. 3 stars\non every level." if spec.sub_lines else "12 worlds. 3 stars on every level."
	var s := UiStyle.label(sub, spec.sub, Color(0.62, 0.95, 1.0), true, HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(s)


## The real level screen: Stages open on world 2, part of the way in, no Premium.
func _stage_screen(px: Vector2i) -> Image:
	var vp := _vp(px, 720.0)
	main = load("res://main.tscn").instantiate()
	main.auto_pause = false
	vp.add_child(main)
	main.toast.visible = false
	for f in ["hint_fidget_done", "hint_tap_done"]:
		SaveData.set_flag(f)
	SaveData.section("unlocks").entitlements = {}
	SaveData.section("stage").stars.clear()
	for i in range(1, 39):
		SaveData.set_stars(i, 3 if i % 4 else 2)
	await _wait(1.0)
	main.hud.menu._on_card("stage")
	await _wait(0.3)
	main._on_menu_play()
	await _wait(0.8)
	var img := await _image(vp)
	vp.queue_free()
	await _wait(0.3)
	return img


## App Store Connect ▸ In-App Purchase ▸ Review Information: what the
## reviewer sees before buying (the Premium screen, iPhone 6.9").
func _iap_review() -> void:
	var vp := _vp(DEVICES.iphone69, 720.0)
	main = load("res://main.tscn").instantiate()
	main.auto_pause = false
	vp.add_child(main)
	main.toast.visible = false
	SaveData.set_flag("hint_fidget_done")
	await _wait(1.0)
	main.open_premium("menu")
	await _wait(1.0)
	await _grab(vp, "res://store/iap/premium_review_1320x2868.png")
	vp.queue_free()
	await _wait(0.3)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
