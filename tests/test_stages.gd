extends TestCase
## 300 Stage levels in 12 worlds; 1–50 free, the rest Premium.


func test_count_and_worlds() -> void:
	eq(StageLevels.count(), 300, "300 levels")
	eq(StageLevels.worlds().size(), 12, "12 worlds")
	var next := 1
	for w: Dictionary in StageLevels.worlds():
		eq(int(w.from), next, "worlds connect")
		next = int(w.to) + 1
	eq(next, 301, "worlds cover every level")
	eq(StageLevels.world_of(1), 0, "level 1")
	eq(StageLevels.world_of(25), 0, "level 25")
	eq(StageLevels.world_of(26), 1, "level 26")
	eq(StageLevels.world_of(300), 11, "level 300")


func test_levels_are_valid_and_unique() -> void:
	var seen := {}
	for id in range(1, 301):
		var l := StageLevels.get_level(id)
		check(not l.is_empty(), "level %d exists" % id)
		var size := int(l.board[0]) * int(l.board[1])
		check(int(l.goal) > 0 and float(l.time_limit) > 0.0 and int(l.max_mistakes) > 0, "level %d has rules" % id)
		var s: Dictionary = l.stars
		check(float(s["3"].time) < float(s["2"].time) and float(s["2"].time) < float(l.time_limit), "level %d: star times in order" % id)
		check(int(s["3"].mistakes) <= int(s["2"].mistakes) and int(s["2"].mistakes) <= int(l.max_mistakes), "level %d: star mistakes in order" % id)
		for group: Array in l.get("pattern", []):
			var members := {}
			for idx in group:
				check(int(idx) >= 0 and int(idx) < size, "level %d: pattern inside the board" % id)
				members[int(idx)] = true
			eq(members.size(), group.size(), "level %d: no bubble twice in one step" % id)
		var key := JSON.stringify([l.board, l.goal, l.max_mistakes, l.difficulty, l.get("decoy_chance", 0), l.get("pattern", [])])
		check(not seen.has(key), "level %d differs from level %s" % [id, seen.get(key)])
		seen[key] = id


func test_free_levels() -> void:
	SaveData.section("unlocks").entitlements = {}
	check(not Premium.stage_level_locked(50), "50 is free")
	check(Premium.stage_level_locked(51), "51 needs Premium")
	check(Premium.stage_level_locked(300), "300 needs Premium")
	SaveData.set_entitlement("premium_unlock", true)
	check(not Premium.stage_level_locked(300), "Premium opens all levels")
	SaveData.section("unlocks").entitlements = {}


func test_texts_match_the_levels() -> void:
	var unlocks: Array = Platform.product("premium_unlock").unlocks
	check("All %d Stage levels" % StageLevels.count() in unlocks, "Premium list names the real number")
