extends "res://world/inventory/briefcase_wrist.gd"

func _init(owner_node: Node3D) -> void:
	super(owner_node)

func _gesture(sample: Dictionary, delta: float):
	if host._desktop:
		super(sample, delta)

func _quick_gesture(sample: Dictionary, delta: float) -> void:
	if host._desktop:
		super(sample, delta)
