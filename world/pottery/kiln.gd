extends "res://world/pottery/vase_store.gd"
## Existing callers keep the kiln entry point. Only opening it needs the wheel UI.
const PANEL := "res://world/pottery/wheel.gd"

static func open(ui:Node,spot:Node3D,clay:=true,id:="",wheel:Array=[])->bool:
	if not is_instance_valid(spot) or not is_instance_valid(ui) or ui.has_node("WorkSurface"):return false
	if not clay and (id=="" or not owns(ui,id)):return false
	if spot.has_meta("companion_wheel"):return false
	var sheet:Control=load(PANEL).new()
	if clay:
		var service:=spot.get_tree().get_first_node_in_group("pony_companions")
		if service!=null and service.allowed("studio"):
			sheet.partners=service.adapters.studio
	sheet.ui=ui
	sheet.spot=spot
	sheet.original=id
	sheet.parts=wheel
	return preload("res://world/household/work_surface.gd").present(ui,spot,sheet)!=null

