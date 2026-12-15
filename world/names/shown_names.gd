extends Translation
## The Names autoload's translation (world/names/names.gd): Godot passes the text of every
## auto-translated node (Label, Label3D, RichTextLabel, Button, menu items) through here before
## it is drawn, so the shown text has the display names while the node's own text does not change.
## An empty result means "no change" and the original text is drawn.

## names.gd rename_text, set by the autoload (no preload back to it: no load cycle).
var rename: Callable


func _get_message(src_message: StringName, _context: StringName) -> StringName:
	if not rename.is_valid(): return StringName()
	var text := String(src_message)
	var renamed: String = rename.call(text)
	return StringName(renamed) if renamed != text else StringName()
