class_name ReviewRules
extends RefCounted
## When to ask for an App Store rating (Apple's own prompt). Only at a happy
## moment, never early, never in the same break as an ad or an upsell, and at
## most once every 120 days on our side (Apple itself caps it at 3 a year).
## Pure function so the rules are unit tested.

const MIN_SESSIONS := 3
const MIN_RUNS := 10
const GAP_DAYS := 120

## state: SaveData "review" section {last_asked: unix s, asked: int}
## ctx: {sessions, total_runs, happy: bool, premium_upsell: bool, rewarded: bool, now}
static func may_ask(state: Dictionary, ctx: Dictionary) -> bool:
	if not bool(ctx.get("happy", false)):
		return false
	if int(ctx.get("sessions", 0)) < MIN_SESSIONS or int(ctx.get("total_runs", 0)) < MIN_RUNS:
		return false
	if bool(ctx.get("premium_upsell", false)) or bool(ctx.get("rewarded", false)):
		return false
	var last := int(state.get("last_asked", 0))
	return last == 0 or int(ctx.get("now", 0)) - last >= GAP_DAYS * 86400
