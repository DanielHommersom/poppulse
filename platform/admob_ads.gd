class_name AdMobAds
extends AdsBackend
## AdMob via the Poing Studios "godot-admob" plugin v5.1 (addons/admob; iOS
## libraries in addons/admob/ios/bin, Godot 4.4–4.7.2). Only used on a device
## where the native plugin is present; desktop / debug use MockAds.
##
## Children play this game (4+), so all requests are child-directed, rated G and
## non-personalised; no advertising identifier is used and nothing asks for
## tracking or consent. Ad units: data/ads.json (test units in debug).

const SINGLETON := "PoingGodotAdMob"

var _units := {}
## Release builds: placement → its own rewarded ad unit (data/ads.json
## "rewarded.placements"), so AdMob reports per button. Empty / missing → the
## shared rewarded unit. Debug builds always use Google's test unit.
var _placement_units := {}
## Loaded rewarded ad per ad unit id.
var _rewarded := {}
var _interstitial: InterstitialAd
var _initialized := false
## Loader objects must stay referenced while they load.
var _loaders: Array = []


static func available() -> bool:
	return Engine.has_singleton(SINGLETON)


func _init(cfg: Dictionary, release := not OS.is_debug_build()) -> void:
	var os_key := "android" if OS.get_name() == "Android" else "ios"
	var which := "release" if release else "test"
	for kind in ["rewarded", "interstitial"]:
		_units[kind] = str(cfg.get("units", {}).get(os_key, {}).get(kind, {}).get(which, ""))
	if which == "release":
		var per: Dictionary = cfg.get("units", {}).get(os_key, {}).get("rewarded", {}).get("placements", {})
		for p in per:
			if str(per[p]).begins_with("ca-app-pub-"):
				_placement_units[p] = str(per[p])


## Ad unit a rewarded placement uses (its own one, else the shared unit).
func unit_for(placement: String) -> String:
	return str(_placement_units.get(placement, _units.rewarded))


## Every distinct rewarded unit, each preloaded once.
func rewarded_units() -> Array:
	var out := [str(_units.rewarded)]
	for u in _placement_units.values():
		if not u in out:
			out.append(u)
	return out


func initialize() -> void:
	if _initialized:
		return
	_initialized = true
	var listener := OnInitializationCompleteListener.new()
	listener.on_initialization_complete = func(_status: InitializationStatus) -> void:
		for unit in rewarded_units():
			_load_rewarded(unit)
		_load_interstitial()
	# Before initialize(), so it applies to every request.
	MobileAds.set_request_configuration(child_safe_configuration())
	MobileAds.set_publisher_first_party_id_enabled(false)
	MobileAds.initialize(listener)


## Google's child treatment: no personalised ads or remarketing, no IDFA, no
## third-party ad vendors; only ads suitable for all ages.
static func child_safe_configuration() -> RequestConfiguration:
	var c := RequestConfiguration.new()
	c.tag_for_child_directed_treatment = RequestConfiguration.TagForChildDirectedTreatment.TRUE
	c.tag_for_under_age_of_consent = RequestConfiguration.TagForUnderAgeOfConsent.TRUE
	c.max_ad_content_rating = RequestConfiguration.MAX_AD_CONTENT_RATING_G
	return c


func reset_consent() -> void:
	UserMessagingPlatform.consent_information.reset()


func _request() -> AdRequest:
	var req := AdRequest.new()
	req.extras = {"npa": "1"}  # never personalised
	return req


func _load_rewarded(unit: String) -> void:
	var loader := RewardedAdLoader.new()
	_loaders.append(loader)
	var cb := RewardedAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: RewardedAd) -> void:
		_rewarded[unit] = ad
		_loaders.erase(loader)
	cb.on_ad_failed_to_load = func(_e: LoadAdError) -> void:
		_loaders.erase(loader)
		_retry(_load_rewarded.bind(unit))
	loader.load(unit, _request(), cb)


func _load_interstitial() -> void:
	var loader := InterstitialAdLoader.new()
	_loaders.append(loader)
	var cb := InterstitialAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: InterstitialAd) -> void:
		_interstitial = ad
		_loaders.erase(loader)
	cb.on_ad_failed_to_load = func(_e: LoadAdError) -> void:
		_loaders.erase(loader)
		_retry(_load_interstitial)
	loader.load(_units.interstitial, _request(), cb)


func _retry(fn: Callable) -> void:
	await Engine.get_main_loop().create_timer(30.0).timeout
	fn.call()


func rewarded_ready(placement: String) -> bool:
	return _rewarded.get(unit_for(placement)) != null


func interstitial_ready(_placement: String) -> bool:
	return _interstitial != null


func show_rewarded(placement: String) -> void:
	var unit := unit_for(placement)
	var ad: RewardedAd = _rewarded.get(unit)
	_rewarded.erase(unit)
	if ad == null:
		rewarded_finished.emit(placement, false)
		return
	var earned := [false]
	ad.full_screen_content_callback.on_ad_dismissed_full_screen_content = func() -> void:
		# Reward and dismiss both arrive deferred from the native side; give a
		# reward that lands just after the dismiss a moment so it isn't lost.
		var until := Time.get_ticks_msec() + 500
		while not earned[0] and Time.get_ticks_msec() < until:
			await Engine.get_main_loop().process_frame
		rewarded_finished.emit(placement, earned[0])
		ad.destroy()
		_load_rewarded(unit)
	ad.full_screen_content_callback.on_ad_failed_to_show_full_screen_content = func(_e: AdError) -> void:
		rewarded_finished.emit(placement, false)
		ad.destroy()
		_load_rewarded(unit)
	var listener := OnUserEarnedRewardListener.new()
	listener.on_user_earned_reward = func(_item: RewardedItem) -> void: earned[0] = true
	ad.show(listener)


func show_interstitial(placement: String) -> void:
	var ad := _interstitial
	_interstitial = null
	if ad == null:
		interstitial_closed.emit(placement)
		return
	ad.full_screen_content_callback.on_ad_dismissed_full_screen_content = func() -> void:
		interstitial_closed.emit(placement)
		ad.destroy()
		_load_interstitial()
	ad.full_screen_content_callback.on_ad_failed_to_show_full_screen_content = func(_e: AdError) -> void:
		interstitial_closed.emit(placement)
		ad.destroy()
		_load_interstitial()
	ad.show()
