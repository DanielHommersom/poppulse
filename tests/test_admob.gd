extends TestCase
## AdMob v5 backend: compiles against the installed plugin, picks the right units.


func test_backend() -> void:
	var cfg := GameMode.load_config("res://data/ads.json")
	var a := AdMobAds.new(cfg)
	var want := "ca-app-pub-3940256099942544/1712485313" if OS.is_debug_build() else "ca-app-pub-3366446717708247/3435736524"
	eq(a._units.rewarded, want, "rewarded unit for this build type (test units in debug)")
	check(not AdMobAds.available(), "no native AdMob on desktop -> Platform uses MockAds")
	check(Platform.ads is MockAds, "mock backend active on desktop")
	eq(str(ProjectSettings.get_setting("admob/general/ios/app_id", "")), "ca-app-pub-3366446717708247~4912469721", "iOS app id configured for the plugin")


func test_ads_are_child_safe() -> void:
	var c := AdMobAds.child_safe_configuration().convert_to_dictionary()
	eq(c.tag_for_child_directed_treatment, 1, "child-directed")
	eq(c.tag_for_under_age_of_consent, 1, "under the age of consent")
	eq(c.max_ad_content_rating, "G", "only ads for all ages")
	eq(AdMobAds.new(GameMode.load_config("res://data/ads.json"))._request().extras.get("npa"), "1", "never personalised")


func test_no_tracking_in_export() -> void:
	check(not Engine.has_singleton("GodotxATT"), "no ATT plugin")
	var cfg := ConfigFile.new()
	if cfg.load("res://export_presets.cfg") != OK:
		return
	for s in cfg.get_sections():
		if not s.ends_with(".options"):
			continue
		check(not "NSUserTrackingUsageDescription" in str(cfg.get_value(s, "application/additional_plist_content", "")), "%s: no tracking text" % s)
		check(not bool(cfg.get_value(s, "plugins/GodotxATT", false)), "%s: ATT plugin off" % s)
		for k in cfg.get_section_keys(s):
			if k == "privacy/tracking_enabled" or k.ends_with("/used_for_tracking"):
				check(not bool(cfg.get_value(s, k)), "%s %s is off" % [s, k])


func test_old_consent_is_forgotten() -> void:
	var st := SaveData.section("ads")
	var saved := st.duplicate()
	st.merge({"consent_done": true, "consent": "obtained", "att": "authorized", "personalized": true, "interstitials_shown": 3}, true)
	Platform._forget_old_consent()
	for key in ["consent_done", "consent", "att", "personalized"]:
		check(not st.has(key), "%s removed" % key)
	eq(int(st.interstitials_shown), 3, "other ad state kept")
	st.clear()
	st.merge(saved)


func test_rewarded_units_per_placement() -> void:
	var cfg := {"units": {"ios": {"rewarded": {"test": "TEST", "release": "ca-app-pub-1/shared",
		"placements": {"continue": "ca-app-pub-1/continue", "daily_retry": "", "level_trial": "ca-app-pub-1/level"}}}}}
	var rel := AdMobAds.new(cfg, true)
	eq(rel.unit_for("continue"), "ca-app-pub-1/continue", "own unit when filled in")
	eq(rel.unit_for("daily_retry"), "ca-app-pub-1/shared", "empty → shared unit")
	eq(rel.unit_for("style_trial"), "ca-app-pub-1/shared", "missing → shared unit")
	eq(rel.rewarded_units().size(), 3, "each distinct unit preloaded once")
	var dbg := AdMobAds.new(cfg, false)
	eq(dbg.unit_for("continue"), "TEST", "debug always uses the test unit")
	eq(dbg.rewarded_units().size(), 1, "debug preloads one test ad")


func test_release_config_has_unit_per_button() -> void:
	var rel := AdMobAds.new(GameMode.load_config("res://data/ads.json"), true)
	var seen := {}
	for p in ["continue", "daily_retry", "level_trial", "style_trial"]:
		var u := rel.unit_for(p)
		check(u.begins_with("ca-app-pub-3366446717708247/") and u != "ca-app-pub-3366446717708247/3435736524", "%s has its own unit" % p)
		seen[u] = true
	eq(seen.size(), 4, "four different rewarded units")
	# Created as Interstitial in AdMob by mistake; RewardedAdLoader needs Rewarded units.
	for old in ["6999653961", "2619369913", "1747327283", "3713968896"]:
		check(not seen.has("ca-app-pub-3366446717708247/" + old), "%s is an interstitial unit" % old)
