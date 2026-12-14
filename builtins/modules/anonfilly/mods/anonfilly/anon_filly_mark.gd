extends RefCounted
## Anonfilly's cutie mark: the grey question mark of the player's AnonPony, as a Texture2D a
## PonyIdentity can carry.
##
## The player's mark is drawn at run time (world/characters/player_pony/anon_mark.gd) because it
## needs no image import. A mod cannot `preload` a game script that is not a Resource, and a
## PonyIdentity's `cutie_mark` must be a real Texture2D resource, so the same glyph ships here as
## `anon_filly_mark.png` beside this file. It is the same artwork: a hook, a short stem and a dot,
## on the same transparent sheet, stored transposed like every other mark (hybrid_mark_fit.gd).
##
## Loading it through this script rather than a preload keeps the mod's own errors local: a
## missing or unimported PNG gives a pony with no mark, never a failed scene.

const MARK := "res://mods/anonfilly/anon_filly_mark.png"

static var _texture: Texture2D


## The mark, or null when the build did not import it.
static func texture() -> Texture2D:
	if _texture != null: return _texture
	if not ResourceLoader.exists(MARK): return null
	_texture = load(MARK) as Texture2D
	return _texture
