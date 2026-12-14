extends RefCounted
## Per-witness earshot since the world was opened. Only the director owns this state.
const ABSENCE_SECONDS := 45.0
const FALLBACK_MINUTES := 120
var _before := {}
var _away_since := {}
var _goodbyes := {}

static func minute_of(stamp: Dictionary) -> int:
	return int(stamp.day) * 1440 + int(stamp.minute)

static func fallback(minute: int) -> int:
	# Exclusive bound, so a line exactly two game hours old is eligible.
	return maxi(0, minute - FALLBACK_MINUTES + 1)

func away(id: String, seconds: float) -> void:
	if not _away_since.has(id): _away_since[id] = seconds

func goodbye(id: String) -> void:
	if _before.has(id): _goodbyes[id] = true

func together(id: String, seconds: float, minute: int) -> int:
	if _away_since.has(id):
		if _goodbyes.has(id) or seconds - float(_away_since[id]) >= ABSENCE_SECONDS:
			_before[id] = minute
		_away_since.erase(id)
		_goodbyes.erase(id)
	if not _before.has(id):
		# Arrival may predate startup or a checkpoint restore. Pin this fallback
		# at first contact so a long walk never ages into its own memories.
		_before[id] = fallback(minute)
	return _before[id]
