extends Node
## Platform services boundary (autoload "Platform").
## Every OS-specific call — haptics, IAP, ads, share and
## achievements later — goes through here so gameplay code never touches
## iOS or Android APIs directly. Native plugins are optional: when one is
## missing the call falls back to a portable implementation or a no-op.

enum Haptic { LIGHT, MEDIUM, HEAVY, ERROR }

## Native singleton exposed by ios/plugins/PopPulseNative (haptics + share sheet).
const NATIVE := "PopPulseNative"
## Minimum gap between two haptics. Taptic engines queue pulses; above ~25/s
## they smear into a buzz and start to lag behind the pops, so we drop extras.
const HAPTIC_MIN_GAP_MS := 40
## Per kind: [duration ms, amplitude] for Input.vibrate_handheld (Core Haptics on iOS).
const HAPTIC_FALLBACK := {
	Haptic.LIGHT: [10, 0.35],
	Haptic.MEDIUM: [18, 0.6],
	Haptic.HEAVY: [30, 1.0],
	Haptic.ERROR: [45, 0.8],
}

## Public privacy policy (US-38); see AppInfo for all public URLs.
const PRIVACY_URL := AppInfo.PRIVACY_URL
const SHARE_DIR := "user://share"

var haptics_enabled := true

var _native: Object
var _quiet := "--test-save" in OS.get_cmdline_user_args()
var _last_haptic_ms := -100000
var _last_haptic_kind := Haptic.LIGHT


func _ready() -> void:
	haptics_enabled = bool(SaveData.get_setting("haptics"))
	SaveData.setting_changed.connect(_on_setting)
	if Engine.has_singleton(NATIVE):
		_native = Engine.get_singleton(NATIVE)
		if _native.has_method("prepare_haptics"):
			_native.prepare_haptics()
	_setup_monetization()


func _process(_delta: float) -> void:
	if store:
		store.poll()


func _on_setting(key: String, value: Variant) -> void:
	if key == "haptics":
		haptics_enabled = bool(value)


# --- Haptics -----------------------------------------------------------------

func haptic(kind: Haptic) -> void:
	if not haptics_enabled or not OS.has_feature("mobile"):
		return
	var now := Time.get_ticks_msec()
	# Within the gap only a *stronger* pulse may replace the previous one.
	if now - _last_haptic_ms < HAPTIC_MIN_GAP_MS and kind <= _last_haptic_kind:
		return
	_last_haptic_ms = now
	_last_haptic_kind = kind
	if _native and _native.has_method("haptic"):
		# UIImpactFeedbackGenerator (light/medium/heavy) / UINotificationFeedbackGenerator (error).
		_native.haptic(int(kind))
		return
	var spec: Array = HAPTIC_FALLBACK[kind]
	Input.vibrate_handheld(int(spec[0]), float(spec[1]))


# --- Monetization (US-27) ----------------------------------------------------------
# One interface for purchases and ads; gameplay / UI never see StoreKit or
# AdMob. Backends: MockStore / MockAds on desktop & debug, real ones on device.

signal purchase_completed(product_id: String)
## reason: cancelled | error | pending (Ask to Buy)
signal purchase_failed(product_id: String, reason: String)
signal entitlements_changed
signal restore_completed(count: int)

const PRODUCTS_PATH := "res://data/products.json"

var store: StoreBackend
var ads: AdsBackend
var _products: Array = []


func _setup_monetization() -> void:
	_products = GameMode.load_config(PRODUCTS_PATH).get("products", [])
	store = _make_store()
	store.setup(_products)
	store.purchased.connect(_on_store_purchased)
	store.failed.connect(func(pid: String, reason: String) -> void: purchase_failed.emit(pid, reason))
	store.restore_finished.connect(func(n: int) -> void: restore_completed.emit(n))
	ads = _make_ads()
	SaveData.session_gap_s = int(AdConfig.load_rules().session_gap_seconds)
	if not "--test-save" in OS.get_cmdline_user_args():
		_fetch_ad_config.call_deferred()


## Remote interstitial rules (core/ad_config.gd): fetched once per launch in the
## background; a failure simply keeps the cached / built-in rules.
func _fetch_ad_config() -> void:
	var http := HTTPRequest.new()
	http.timeout = 10.0
	add_child(http)
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code == 200 and AdConfig.apply_remote(body.get_string_from_utf8()):
			SaveData.session_gap_s = int(AdConfig.load_rules().session_gap_seconds))
	if http.request(AdConfig.REMOTE_URL) != OK:
		http.queue_free()


## RevenueCat on a device (iOS / Android) when its plugin and API key are
## there; the mock only in debug builds. A release build never falls back to
## the mock store, so Premium can never be "bought" for free.
func _make_store() -> StoreBackend:
	var rc_cfg: Dictionary = GameMode.load_config(PRODUCTS_PATH).get("revenuecat", {})
	var key := str(rc_cfg.get("android_api_key" if OS.get_name() == "Android" else "ios_api_key", ""))
	if RevenueCatStore.available() and key != "":
		return RevenueCatStore.new(Engine.get_singleton(RevenueCatStore.SINGLETON), key)
	if Engine.has_singleton("InAppStore"):
		return AppStore.new(Engine.get_singleton("InAppStore"))
	if OS.is_debug_build() or not OS.has_feature("mobile"):
		return MockStore.new(get_tree())
	push_error("Store unavailable: RevenueCat plugin or API key missing")
	return UnavailableStore.new()


## AdMob when the Poing Studios addon is installed (US-31); mock otherwise.
func _make_ads() -> AdsBackend:
	if OS.has_feature("mobile") and AdMobAds.available():
		return AdMobAds.new(GameMode.load_config("res://data/ads.json"))
	return MockAds.new(self)


# --- Ads without tracking -----------------------------------------------------------
# Pop Pulse is rated 4+ and children play it, so every ad request is marked
# child-directed (AdMobAds.child_safe_configuration). There is no ATT prompt and
# no consent form: nothing is personalised, for anyone. Never for Premium.

var ads_started := false


## Starts the ads SDK, once per launch: main.gd calls it after the splash.
func start_ads() -> void:
	if ads_started or ads_disabled():
		return
	ads_started = true
	_forget_old_consent()
	ads.initialize()


## Versions up to 1.1 asked for ad consent and tracking; drop those answers.
func _forget_old_consent() -> void:
	var st := SaveData.section("ads")
	if not st.has("consent_done"):
		return
	for key in ["consent_done", "consent", "att", "personalized"]:
		st.erase(key)
	SaveData.mark_dirty()
	ads.reset_consent()


func products() -> Array:
	return _products


func product(product_id: String) -> Dictionary:
	for p: Dictionary in _products:
		if p.id == product_id:
			return p
	return {}


## Owned (directly or through a bundle). Cached locally in SaveData, so it
## works offline and before the store answered.
func is_entitled(product_id: String) -> bool:
	return SaveData.has_entitlement(product_id)


func purchase(product_id: String) -> void:
	if is_entitled(product_id):
		purchase_completed.emit(product_id)
		return
	store.purchase(product_id)


func restore_purchases() -> void:
	store.restore()


## Localised price from the store ("" until known — never hardcoded).
func get_price(product_id: String) -> String:
	return store.price(product_id)


func _on_store_purchased(product_id: String) -> void:
	var p := product(product_id)
	var grants: Array = p.get("grants", [product_id])
	for g in grants:
		SaveData.set_entitlement(str(g), true)
	purchase_completed.emit(product_id)
	entitlements_changed.emit()


# --- Ads (US-27 / US-31…33) -----------------------------------------------------------------

## Premium players never see ads; rewarded perks are simply granted to them.
func ads_disabled() -> bool:
	return is_entitled("premium_unlock")


func can_show_rewarded(placement: String) -> bool:
	if ads_disabled():
		return true
	return ads_started and ads != null and ads.rewarded_ready(placement)


## Shows a rewarded ad; resolves true only if it was watched to the end.
func show_rewarded(placement: String) -> bool:
	if ads_disabled():
		return true
	if not can_show_rewarded(placement):
		return false
	ads.show_rewarded(placement)
	while true:
		var r: Array = await ads.rewarded_finished
		if r[0] == placement:
			return bool(r[1])
	return false


## Apple's in-app rating prompt (PopPulseNative → SKStoreReviewController).
## Apple decides whether it really appears; ReviewRules decides when we ask.
var review_requests := 0


func request_review() -> void:
	review_requests += 1
	if _native and _native.has_method("request_review"):
		_native.request_review()
	elif OS.is_debug_build():
		print("[Platform] review prompt (mock)")


## Interstitial at a natural break; the frequency rules decide (US-33).
## Resolves true when an ad was actually shown.
func maybe_show_interstitial(placement: String) -> bool:
	if ads_disabled() or not ads_started or ads == null or not ads.interstitial_ready(placement):
		return false
	ads.show_interstitial(placement)
	await ads.interstitial_closed
	return true


# --- Share (US-20) ------------------------------------------------------------

## Opens the native share sheet with an image + text. Without the native plugin
## (desktop) the PNG is saved and revealed, and the text goes to the clipboard.
## Returns the saved file path.
func share_image(image: Image, text: String, reveal := true) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHARE_DIR))
	var path := ProjectSettings.globalize_path(SHARE_DIR + "/poppulse_result.png")
	image.save_png(path)
	var full := "%s %s" % [text, AppInfo.store_url()]
	if _native and _native.has_method("share_image"):
		_native.share_image(path, full)
	else:
		DisplayServer.clipboard_set(full)
		if reveal:
			OS.shell_show_in_file_manager(path)
	return path


## Settings ▸ Tell a friend: opens WhatsApp with a ready-made message
## (wa.me is a universal link: the app when installed, else WhatsApp Web).
func tell_a_friend() -> void:
	var text := "I'm hooked on %s — pop the glowing bubbles before they fade! Can you beat my score? %s" % [AppInfo.NAME, AppInfo.store_url()]
	open_url("https://wa.me/?text=" + text.uri_encode())


## Last URL opened (tests / dev scenarios check it instead of launching a browser).
var last_opened_url := ""


func open_url(url: String) -> void:
	last_opened_url = url
	if _quiet:
		return
	if _native and _native.has_method("open_url"):
		_native.open_url(url)
	else:
		OS.shell_open(url)


# --- Accessibility (US-36) ---------------------------------------------------------

## iOS Settings ▸ Accessibility ▸ Motion ▸ Reduce Motion.
func system_reduce_motion() -> bool:
	if _native and _native.has_method("system_reduce_motion"):
		return bool(_native.system_reduce_motion())
	return "--reduce-motion" in OS.get_cmdline_user_args()


# --- Screen ------------------------------------------------------------------

## Safe-area insets (notch, home indicator) converted to viewport units.
func safe_margins(viewport_size: Vector2) -> Dictionary:
	var m := {"top": 0.0, "bottom": 0.0, "left": 0.0, "right": 0.0}
	if not OS.has_feature("mobile"):
		# Desktop preview of an iPhone notch + home indicator: run with `-- --fake-notch`.
		if "--fake-notch" in OS.get_cmdline_user_args():
			m.top = viewport_size.x * 0.165
			m.bottom = viewport_size.x * 0.09
		return m
	var screen := Vector2(DisplayServer.screen_get_size())
	if screen.x <= 0.0 or screen.y <= 0.0:
		return m
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var k := viewport_size.x / screen.x
	m.top = safe.position.y * k
	m.bottom = (screen.y - safe.end.y) * k
	m.left = safe.position.x * k
	m.right = (screen.x - safe.end.x) * k
	return m
