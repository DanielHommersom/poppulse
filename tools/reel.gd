extends "res://tools/scenario.gd"
## Raw gameplay clips for social Reels: the real game, driven by scripted input
## with human timing (no instant taps, hesitation, fat-finger misses). No time
## skips — every second plays out like an iOS screen recording.
## Record with Godot's movie maker (writes PNG frames + a WAV of the game audio):
##   Godot --path . --write-movie <dir>/f.png --fixed-fps 30 res://tools/reel.tscn \
##     -- --test-save --fresh --fake-notch --size=WxH --scenario=reel_score
##   swift tools/make_reel_clip.swift <dir> <out.mp4>


func _gauss(mean: float, sd: float, lo: float, hi: float) -> float:
	return clampf(randfn(mean, sd), lo, hi)


func _setup_clean() -> void:
	main.toast.visible = false
	SaveData.set_flag("hint_fidget_done")
	SaveData.set_flag("hint_tap_done")


## A player picking up the phone: pops a few bubbles on the menu board, then plays.
func _fidget_then(mode_id: String) -> void:
	if mode_id != "":
		await wait(0.6)
		main.hud.menu._on_card(mode_id)
	await wait(0.9)
	for i in [6, 11, 8]:
		tap_bubble(main.board.bubbles[i % main.board.bubbles.size()])
		await wait(_gauss(0.28, 0.06, 0.18, 0.4))
	await wait(0.7)


func _oldest_active():
	var best = null
	for b in main.mode._active:
		if best == null or b.lit_at < best.lit_at:
			best = b
	return best


func _neighbour_idle(b):
	var idle: Array = main.board.bubbles.filter(func(x) -> bool: return x.state == Bubble.State.IDLE and not (x in main.mode._active))
	if idle.is_empty():
		return null
	idle.sort_custom(func(x, y) -> bool: return x.position.distance_to(b.position) < y.position.distance_to(b.position))
	return idle[0]


## One Score-mode run. `skill`: mean reaction (s). `miss`: chance a tap lands on a
## neighbouring bubble. `drop_at_combo`: >0 → after that combo the player fumbles once.
func _play_score(skill: float, miss: float, drop_at_combo := 0) -> void:
	var dropped := false
	while main.state == main.GameState.PLAYING:
		var b = _oldest_active()
		if b == null:
			await get_tree().process_frame
			continue
		await wait(_gauss(skill, skill * 0.18, 0.2, skill * 2.0))
		if not is_instance_valid(b) or not (b in main.mode._active) or main.state != main.GameState.PLAYING:
			continue
		var fumble := randf() < miss
		if drop_at_combo > 0:
			fumble = false
			if not dropped and main.mode.combo >= drop_at_combo:
				fumble = true
				dropped = true
		if fumble:
			var n = _neighbour_idle(b)
			if n:
				tap_bubble(n)
				await wait(_gauss(0.35, 0.08, 0.2, 0.6))  # "argh" beat
				continue
		tap_bubble(b)


func _wait_state(s: int) -> void:
	while main.state != s:
		await get_tree().process_frame


# --- Reel clips --------------------------------------------------------------

## Concept 5: full 60 s Score run that climbs to ×8, holds it, then the combo breaks.
func s_reel_score() -> void:
	_setup_clean()
	await _fidget_then("score")
	main._on_menu_play()
	await _wait_state(main.GameState.PLAYING)
	await _play_score(0.36, 0.0, 44)
	await wait(4.5)
	print("score=", main.mode.score, " best_combo=", main.mode.best_combo)


## Clean 60 s Score run for a "can you beat it?" clip. Reaction mean via --skill=0.32.
func s_reel_score_clean() -> void:
	var skill := 0.32
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--skill="):
			skill = float(a.get_slice("=", 1))
	_setup_clean()
	await _fidget_then("score")
	main._on_menu_play()
	await _wait_state(main.GameState.PLAYING)
	await _play_score(skill, 0.0)
	await wait(4.5)
	print("score=", main.mode.score, " best_combo=", main.mode.best_combo)


## Concept 1a: the overconfident player — keeps jumping the gun.
func s_reel_reflex_fail() -> void:
	_setup_clean()
	await _fidget_then("reflex")
	main._on_menu_play()
	await _play_reflex([0, 1, 3, 4, 7], 0.34, 0.05)
	await wait(4.5)
	print("times=", main.mode.times, " early=", main.mode.early)


## Concept 1b: the calm player — ten clean reactions.
func s_reel_reflex_clean() -> void:
	_setup_clean()
	await _fidget_then("reflex")
	main._on_menu_play()
	await _play_reflex([], 0.255, 0.022)
	await wait(4.5)
	print("times=", main.mode.times)


## `early_before`: stimulus numbers (0-based) the player taps early before.
func _play_reflex(early_before: Array, mean: float, sd: float) -> void:
	await _wait_state(main.GameState.PLAYING)
	var m = main.mode
	var early_left := {}
	for i in early_before:
		early_left[i] = 1 if i != 1 else 2  # stimulus 1: twice in a row
	while main.state == main.GameState.PLAYING:
		if m.phase == m.Phase.WAITING and early_left.get(m.times.size(), 0) > 0:
			await wait(_gauss(0.7, 0.2, 0.35, 1.0))
			if m.phase == m.Phase.WAITING:
				early_left[m.times.size()] -= 1
				var idle: Array = main.board.bubbles.filter(func(x) -> bool: return x.state == Bubble.State.IDLE)
				tap_bubble(idle.pick_random())
				await wait(0.4)
			continue
		if m.phase == m.Phase.LIT:
			while m._lit_usec == 0 and m.phase == m.Phase.LIT:
				await get_tree().process_frame
			var react := _gauss(mean, sd, 0.19, 0.6)
			await wait(react)
			if m.phase == m.Phase.LIT and m._target:
				var t = m._target
				# Movie maker renders slower than real time; stamp the press at the
				# human reaction time so the shown ms matches what was played.
				main.board.last_press_usec = m._lit_usec + int(react * 1000000.0)
				t.press_down()
				main._on_bubble_pressed(t)
				t.release()
		await get_tree().process_frame


## Concept 3: watches and repeats, climbs to a long pattern, then slips.
func s_reel_memory() -> void:
	_setup_clean()
	await _fidget_then("memory")
	main._on_menu_play()
	await _wait_state(main.GameState.PLAYING)
	var m = main.mode
	var fail_len := 12
	while main.state == main.GameState.PLAYING:
		while m.phase != m.Phase.INPUT and main.state == main.GameState.PLAYING:
			await get_tree().process_frame
		if main.state != main.GameState.PLAYING:
			break
		await wait(_gauss(0.55, 0.12, 0.35, 0.9))
		var pat: Array = m.pattern.duplicate()
		for k in pat.size():
			var idx: int = pat[k]
			if pat.size() >= fail_len and k == pat.size() - 3:
				await wait(0.9)  # hesitates…
				idx = (idx + 4) % main.board.bubbles.size()
				if idx == pat[k]:
					idx = (idx + 1) % main.board.bubbles.size()
			tap_bubble(main.board.bubbles[idx])
			if idx != pat[k]:
				break
			# slower and more careful as the pattern grows
			await wait(_gauss(0.36 + pat.size() * 0.012, 0.07, 0.22, 0.8))
		while m.phase == m.Phase.INPUT:
			await get_tree().process_frame
	await wait(4.5)
	print("memory completed=", m.completed)


## Concept 4: taps the Daily Challenge card and plays today's official run.
func s_reel_daily() -> void:
	_setup_clean()
	await wait(1.4)
	main.start_daily()
	await _wait_state(main.GameState.PLAYING)
	print("daily mode=", main.mode.mode_id, " title=", main.daily.challenge.title)
	match main.mode.mode_id:
		"score", "stage":
			await _play_score(0.36, 0.04)
		"reflex":
			await _play_reflex([2], 0.27, 0.03)
		_:
			while main.state == main.GameState.PLAYING:
				await wait(0.5)
	await wait(5.0)


## Concept 2: four friends, Pass & Play (Score). Player 3 never typed a name — and wins.
func s_reel_party() -> void:
	_setup_clean()
	await wait(0.8)
	main.hud.menu._on_card("party")
	await wait(0.7)
	main._on_menu_play()
	await wait(0.8)
	var setup = main.party_setup
	setup._mode = "score"
	setup._count = 4
	setup.refresh()
	await wait(0.6)
	var names := ["Mike", "Sophie", "", "Tom"]
	for i in names.size():
		var le: LineEdit = setup._names[i]
		for c in names[i]:
			le.text += c
			le.caret_column = le.text.length()
			await wait(_gauss(0.16, 0.05, 0.08, 0.3))
		await wait(0.5)
	await wait(0.6)
	setup._on_start()
	# reaction mean / fumble chance per player — Player 3 is the quiet killer
	var skill := [[0.42, 0.05], [0.38, 0.04], [0.3, 0.0], [0.5, 0.09]]
	for turn in 4:
		while not main.party_pass.is_open():
			await get_tree().process_frame
		await wait(_gauss(1.6, 0.3, 1.1, 2.2))
		main.party_pass.close()
		main.party_pass.ready_pressed.emit()
		await _wait_state(main.GameState.PLAYING)
		await _play_score(skill[turn][0], skill[turn][1])
	while not main.party_ranking.visible:
		await get_tree().process_frame
	await wait(5.0)
	print("scores: ", main.party.players.map(func(p): return [p.name, p.score]))
