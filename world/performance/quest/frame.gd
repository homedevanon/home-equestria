extends RefCounted
## Quest profile package: the frame itself. Refresh rate and CPU/GPU levels at XR start, and the
## Quality pins that are not about one kind of content.
const QUEST := preload("res://world/performance/quest_profile.gd")


static func pins() -> Dictionary:
	return {}


## The XR session just started on this viewport (world/game_player_rig.gd).
static func xr_started(iface: XRInterface, _viewport: Viewport) -> void:
	if iface == null: return
	var notes := PackedStringArray()
	# 72 Hz on purpose: the budget is 13.9 ms. A headset left at 90 or 120 Hz by another setting
	# would turn the same frame into missed refreshes.
	if QUEST.cut(&"refresh_72") and iface.has_method("get_available_display_refresh_rates"):
		var rates: Array = iface.call("get_available_display_refresh_rates")
		var now := float(iface.get("display_refresh_rate"))
		if rates.has(72.0) and not is_equal_approx(now, 72.0):
			iface.set("display_refresh_rate", 72.0)
			notes.append("refresh %.0f -> 72 Hz" % now)
		else:
			notes.append("refresh %.0f Hz (offered %s)" % [now, str(rates)])
	# Sustained-high clocks for both: the runtime otherwise starts an app on a lower level and
	# raises it only after frames were late.
	if QUEST.cut(&"perf_levels") and iface.has_method("set_cpu_level") and iface.has_method("set_gpu_level"):
		iface.call("set_cpu_level", 2)   # OpenXRInterface.PERF_SETTINGS_LEVEL_SUSTAINED_HIGH
		iface.call("set_gpu_level", 2)
		notes.append("CPU and GPU level sustained-high")
	# Trial cut gpu_boost: GPU level BOOST (3) in place of sustained-high. The first headset run
	# had the GPU at 545 of 690 MHz on sustained-high. Meta rules: BOOST is a request, not a
	# promise; the runtime can hold it for a short time only and lowers it when the headset
	# gets hot. Meta says apps that use its dynamic resolution get a higher GPU level, but our
	# main APK has dynamic resolution off (it made far objects look like pixel art). Read the
	# GPU clock in the log to see if the runtime gave the level.
	if QUEST.trial(&"gpu_boost") and iface.has_method("set_gpu_level"):
		iface.call("set_gpu_level", 3)   # OpenXRInterface.PERF_SETTINGS_LEVEL_BOOST
		notes.append("TRIAL GPU level boost")
	# Cut foveation (on by default since quest-perf-3; the owner tested medium on the headset:
	# 12 -> 17-21 FPS, no visible loss): fixed foveation level 2 (medium). Trial cuts
	# foveation_low and foveation_high (off unless the switch file names them) override the level;
	# foveation_medium is the default level and stays accepted as a trial name. off="foveation"
	# turns it off. Fewer pixels are shaded toward the edge of each eye; the centre keeps full density.
	# How it works on Godot 4.5 with Vulkan (Mobile renderer): the engine always asks for
	# XR_FB_foveation, XR_FB_foveation_configuration and XR_FB_foveation_vulkan, and makes the eye
	# swapchain with a fragment density map. The Meta runtime fills that map from the level.
	# The renderer uses the map only when the viewport vrs_mode is VRS_XR. The level is sent to
	# the runtime at once, or when the swapchain is made if it is not made yet; so a set here at
	# XR start is early enough and no build-time project setting is necessary.
	# (xr/openxr/foveation_level in project.godot is only the start value; it is 0 now.)
	# Dynamic foveation is off: it would move between low and the level as GPU load changes.
	var level := 3 if QUEST.trial(&"foveation_high") else (1 if QUEST.trial(&"foveation_low") \
		else (2 if QUEST.cut(&"foveation") or QUEST.trial(&"foveation_medium") else 0))
	if level > 0 and "foveation_level" in iface:
		var supported := bool(iface.call("is_foveation_supported")) if iface.has_method("is_foveation_supported") else false
		iface.set("foveation_dynamic", false)
		iface.set("foveation_level", level)
		_viewport.vrs_mode = Viewport.VRS_XR
		notes.append("fixed foveation level %d (read back %d, runtime support %s, viewport vrs XR)"
			% [level, int(iface.get("foveation_level")), "yes" if supported else "NO"])
	print("[quest] XR start: ", ", ".join(notes) if not notes.is_empty() else "nothing changed")
	QUEST.mark("xr_started")
