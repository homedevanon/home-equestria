extends RefCounted
## Every pony's own tea (user 2026-11-14: "each ponies own kind"). slug -> the item food:tea-<slug>
## (merge/world/food/definitions.json) and its model models/teacup_<slug>.scn (tools/tea_time/
## make_tea_scenes.gd tints the tea with `color`). Ponies not listed pour DEFAULT.

const BY_PONY := {
	"fluttershy": "chamomile",
	"rarity": "earl-grey",
	"twilight_sparkle": "jasmine",
	"applejack": "apple-cinnamon",
	"pinkie_pie": "strawberry",
	"rainbow_dash": "peppermint",
	"spike": "rooibos",
}
const DEFAULT := "black"

const KINDS := {
	"chamomile": {"name": "Chamomile Tea", "color": Color(0.86, 0.66, 0.26)},
	"earl-grey": {"name": "Earl Grey", "color": Color(0.52, 0.29, 0.12)},
	"jasmine": {"name": "Jasmine Green Tea", "color": Color(0.66, 0.70, 0.32)},
	"apple-cinnamon": {"name": "Apple Cinnamon Tea", "color": Color(0.62, 0.28, 0.10)},
	"strawberry": {"name": "Strawberry Sugar Tea", "color": Color(0.86, 0.32, 0.36)},
	"peppermint": {"name": "Peppermint Tea", "color": Color(0.58, 0.68, 0.32)},
	"rooibos": {"name": "Rooibos Tea", "color": Color(0.62, 0.21, 0.08)},
	"black": {"name": "Black Tea", "color": Color(0.40, 0.20, 0.08)},
}


static func slug_for(pony: String) -> String:
	return str(BY_PONY.get(pony, DEFAULT))


static func item_for(pony: String) -> String:
	return "food:tea-" + slug_for(pony)
