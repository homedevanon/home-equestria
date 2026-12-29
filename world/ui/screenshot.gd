extends Node
## F12 saves the picture on the screen as a full-size PNG in Pictures/Home Equestria (the journal
## pictures' folder), or in user://screenshots when that folder cannot be written. The picture is
## read back without waiting for the graphics card (save_preview.gd) and written on a worker
## thread. The short notice comes after the picture, and not at all while F10 hides the interface.

const TYPING := preload("res://autoload/typing_guard.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const PREVIEW := preload("res://world/saves/save_preview.gd")
const PICTURES := preload("res://world/ui/journal_picture.gd")
const NOTICE := preload("res://world/ui/gift_notice.gd")
const HIDE := preload("res://world/ui/hide_ui.gd")
const FALLBACK := "user://screenshots"
const WAIT_MS := 2000
const MOST_AT_ONCE := 4

var game: Node
## Where pictures go; empty = the system's Pictures folder. Checks use their own folder.
var folder := ""
var saved: Array[String] = []   # this session's pictures
var _notice: Control
var _jobs: Dictionary = {}      # worker task id -> {"frame", "path"}
var _names := Mutex.new()
var _taken: Dictionary = {}     # names given out this session


func setup(host: Node) -> void:
	game = host


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.physical_keycode != KEY_F12: return
	if key.shift_pressed or key.ctrl_pressed or key.alt_pressed or key.meta_pressed or TYPING.active(): return
	get_viewport().set_input_as_handled()
	take()


func take() -> void:
	if _jobs.size() >= MOST_AT_ONCE: return
	var when := stamp()
	if notice_up():
		# The last picture's notice goes first; one frame is drawn without it.
		_notice.stop()
		if not await SHUTDOWN.rendered_frame(self): return
	var frame: Variant = PREVIEW.request(get_viewport())
	if frame == null: frame = _read_now()
	if frame == null: _tell("No screenshot", "There was no picture to save.", "info"); return
	keep(frame, when)


## The picture on the screen at once: for a renderer that cannot read back in the background, and
## for a headset's desktop window.
func _read_now() -> Image:
	if DisplayServer.get_name() == "headless": return null
	var texture := get_viewport().get_texture()
	var image: Image = texture.get_image() if texture != null else null
	return image if image != null and not image.is_empty() else null


## Writes `frame` (an Image, or a picture still on its way from the graphics card) on a worker.
func keep(frame: Variant, when: String) -> void:
	var job := {"frame": frame, "path": ""}
	_jobs[WorkerThreadPool.add_task(_write.bind(job, when, folder), false, "Screenshot")] = job
	set_process(true)


static func stamp() -> String:
	var now := Time.get_datetime_dict_from_system()
	return "%04d%02d%02d_%02d%02d%02d" % [now.year, now.month, now.day, now.hour, now.minute, now.second]


func notice_up() -> bool:
	return is_instance_valid(_notice) and _notice.visible


func _process(delta: float) -> void:
	for id: int in _jobs.keys():
		if not WorkerThreadPool.is_task_completed(id): continue
		WorkerThreadPool.wait_for_task_completion(id)
		var path := str((_jobs[id] as Dictionary).path)
		_jobs.erase(id)
		if path.is_empty():
			push_warning("[screenshot] the picture could not be saved")
			_tell("Screenshot failed", "The picture could not be saved.", "info")
			continue
		saved.append(path)
		print("[screenshot] ", path.get_file())
		_tell("Screenshot saved", path.get_file(), "check")
	if notice_up():
		if HIDE.active(get_tree()): _notice.stop()
		else: _notice.tick(delta, {})
	if _jobs.is_empty() and not notice_up(): set_process(false)


func _tell(title: String, line: String, icon: String) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or HIDE.active(get_tree()): return
	if not is_instance_valid(_notice):
		_notice = NOTICE.new()
		_notice.attach(self, camera, is_instance_valid(game) and game.get("xr_active") == true)
	_notice._camera = camera
	_notice.present(title, line, icon, "")
	set_process(true)


# ------------------------------------------------------------------ on the worker
func _write(job: Dictionary, when: String, where: String) -> void:
	var image: Image = (job.frame as PREVIEW.Pending).wait(WAIT_MS) if job.frame is PREVIEW.Pending else job.frame as Image
	if image == null or image.is_empty(): return
	if image.is_compressed() and image.decompress() != OK: return
	image.convert(Image.FORMAT_RGB8)
	for place: String in [where if not where.is_empty() else PICTURES.folder(), ProjectSettings.globalize_path(FALLBACK)]:
		var path := _free_name(place, when)
		if path.is_empty(): continue
		if image.save_png(path) == OK:
			job.path = path
			return


## HomeEquestria_20261229_145012.png, then _2, _3 within the same second; "" when the folder
## cannot be made.
func _free_name(place: String, when: String) -> String:
	DirAccess.make_dir_recursive_absolute(place)
	if not DirAccess.dir_exists_absolute(place): return ""
	var stem := place.path_join("HomeEquestria_" + when)
	var path := stem + ".png"
	var n := 2
	_names.lock()
	while _taken.has(path) or FileAccess.file_exists(path):
		path = "%s_%d.png" % [stem, n]; n += 1
	_taken[path] = true
	_names.unlock()
	return path


func _exit_tree() -> void:
	for id: int in _jobs:
		# The main thread waits here, so a readback still on its way can no longer arrive.
		var frame: Variant = (_jobs[id] as Dictionary).frame
		if frame is PREVIEW.Pending: (frame as PREVIEW.Pending).cancel()
		WorkerThreadPool.wait_for_task_completion(id)
	_jobs.clear()
