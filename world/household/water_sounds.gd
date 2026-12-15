extends RefCounted
## One spatial source per fixture, plus a short tail when a tap closes.
## In particular the listener may be *inside* the bath. Limit near gain.
const CLIPS := {
	"sink": preload("res://world/household/fixtures/sink.res"),
	"basin": preload("res://world/household/fixtures/basin.res"),
	"lens_sink": preload("res://world/household/fixtures/lens_sink.res"),
	"shower": preload("res://world/household/fixtures/shower.res"),
	"bath": preload("res://world/household/fixtures/bath_fill.res"),
	"soak": preload("res://world/household/fixtures/bath_rest.res"),
	"step": preload("res://world/household/fixtures/bath_move.res"),
	"wc": preload("res://world/household/fixtures/flush.res"),
	"cistern": preload("res://world/household/fixtures/cistern.res"),
	"wash_brush": preload("res://world/household/fixtures/wash_brush.res"),
	"plant": preload("res://world/household/fixtures/water_plants.res")
}
const TRIM := {"sink":-17.5,"basin":-17.5,"lens_sink":-18.0,"cistern":-18.0,
	"shower":-17.5,"bath":-16.5,"soak":-14.0,"step":-12.0,"wc":-16.5,
	"plant":-16.5,"wash_brush":-13.5}
const HEIGHT := {"sink":.82,"basin":.72,"lens_sink":.72,"cistern":.59,"shower":1.13,
	"bath":.48,"soak":.41,"step":.39,"wc":.32,"wash_brush":.82,"plant":.37}


static func _fade_out(source: AudioStreamPlayer3D, length: float) -> void:
	if not is_instance_valid(source): return
	var old: Tween = source.get_meta("envelope") if source.has_meta("envelope") else null
	if is_instance_valid(old) and old.is_valid(): old.kill()
	source.name = "RunTail"
	var tween := source.create_tween()
	tween.tween_property(source, "volume_db", -62.0, length).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_callback(source.queue_free)


static func play(body: Node3D, key: String, on := true) -> void:
	key = "plant" if key == "trellis" else key
	if not CLIPS.has(key): return
	var stream: AudioStreamOggVorbis = CLIPS[key]
	var old := body.get_node_or_null("Run") as AudioStreamPlayer3D
	if on and old and old.playing and old.stream == stream: return
	var tail := body.get_node_or_null("RunTail") as AudioStreamPlayer3D
	if tail:
		tail.stop()
		body.remove_child(tail)
		tail.queue_free()
	if old: _fade_out(old, .38 if key == "soak" else .194)
	if not on: return
	var source := AudioStreamPlayer3D.new()
	source.name = "Run"
	source.stream = stream
	source.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	var level := float(TRIM[key])
	source.unit_size = .94
	source.max_db = level + 1.0
	source.max_distance = 3.6 if key in ["soak", "step", "plant", "wash_brush"] else 5.35
	source.position.y = float(HEIGHT[key])
	source.volume_db = -63.0 if stream.loop or key == "bath" else level
	body.add_child(source)
	if not stream.loop: source.finished.connect(source.queue_free, CONNECT_ONE_SHOT)
	source.play(randf_range(0.0, stream.get_length() * .76) if stream.loop else 0.)
	if source.volume_db != level:
		var tween := source.create_tween()
		source.set_meta("envelope",tween)
		tween.tween_property(source,"volume_db",level,.39 if key=="soak" else .119).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
