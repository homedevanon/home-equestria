extends Node3D
## An invisible seat you can put anywhere (dev 2026-09-26): on a sofa, a wall, a rock, a cloud.
## Place it at the sitting surface with its -Z pointing the way the sitter faces. Ponies find it
## through Seating (walk up, hop on, sit) and Anon sits on it with E (desktop) or by aiming the
## right controller at it and pulling the trigger (VR).
##
## A pony sitting here may overlap any StaticBody3D named "SeatUpper" beside this node (a
## backrest, arms); give the seat surface itself a solid body underneath so she is supported.

## How deep the seat is front to back (metres); ponies stand this far in front before hopping on.
@export var depth := 0.45
@export var for_ponies := true:
	set(value):
		if for_ponies == value: return
		for_ponies = value
		if is_inside_tree(): _sync_pony_access()
@export var for_player := true
@export var floor_sit := false

func _enter_tree() -> void:
	if for_player: add_to_group("player_seats")
	_sync_pony_access()

## Packed rooms can change the audience of an existing seat after it
## entered the tree. Keep search and reservation in agreement.
func _sync_pony_access() -> void:
	var seating := get_tree().get_first_node_in_group("pony_seating")
	if for_ponies:
		if not is_in_group("pony_seats"): add_to_group("pony_seats")
		if seating != null: seating.register_seat(self)
	else:
		if is_in_group("pony_seats"): remove_from_group("pony_seats")
		if seating != null: seating.unregister_seat(self)

func _ready() -> void:
	set_meta("depth", depth)
	if floor_sit: set_meta("floor_sit", true)

func _exit_tree() -> void:
	var seating := get_tree().get_first_node_in_group("pony_seating") if is_inside_tree() else null
	if seating != null: seating.unregister_seat(self)

## Nobody (pony or player) is sitting here.
func free_for(who: Object = null) -> bool:
	var occupant: Variant = get_meta("occupant") if has_meta("occupant") else null
	if is_instance_valid(occupant):return occupant==who
	if has_meta(&"table_booking"):
		var booking:Dictionary=get_meta(&"table_booking")
		var table:Node=booking.table.get_ref()
		if table!=null and table.town.ready_today():
			var e:Dictionary=table.town.data().events.get(booking.kind,{})
			var member:Dictionary=e.get("members",{}).get(booking.guest,{})
			if not member.is_empty() and member.phase not in table.town.R.CLOSED:
				return is_instance_valid(who) and table.town.service.actor(booking.guest)==who
	return true
