extends TestCase
## When the game asks for an App Store rating.

const DAY := 86400


func _ctx(extra := {}) -> Dictionary:
	var c := {"sessions": 5, "total_runs": 20, "happy": true, "premium_upsell": false, "rewarded": false, "now": 1000 * DAY}
	c.merge(extra, true)
	return c


func test_rules() -> void:
	check(ReviewRules.may_ask({}, _ctx()), "happy moment, engaged player, never asked → ask")
	check(not ReviewRules.may_ask({}, _ctx({"happy": false})), "only at a happy moment")
	check(not ReviewRules.may_ask({}, _ctx({"sessions": 2})), "not in the first sessions")
	check(not ReviewRules.may_ask({}, _ctx({"total_runs": 9})), "not before 10 games")
	check(not ReviewRules.may_ask({}, _ctx({"premium_upsell": true})), "not together with a Premium offer")
	check(not ReviewRules.may_ask({}, _ctx({"rewarded": true})), "not right after a rewarded video")
	check(not ReviewRules.may_ask({"last_asked": 1000 * DAY - 30 * DAY}, _ctx()), "not again within 120 days")
	check(ReviewRules.may_ask({"last_asked": 1000 * DAY - 121 * DAY}, _ctx()), "again after 120 days")
