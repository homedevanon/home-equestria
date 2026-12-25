extends RefCounted
## The story journal in one SQLite file per world (user://worlds/<id>/story.db): every line
## spoken, every event the game records, who witnessed each one, the running story summary,
## open threads on each pony's mind and the token ledger. Append-only rows; queries by pony,
## day and words. Uses the godot-sqlite addon (addons/godot-sqlite, no FTS5: word search is LIKE).
## available() is false when the addon is missing; callers then keep the old JSON memory.

const SCHEMA := [
	"CREATE TABLE IF NOT EXISTS lines (id INTEGER PRIMARY KEY, day INTEGER, minute INTEGER, place TEXT, kind TEXT, speaker TEXT, listener TEXT, text TEXT)",
	"CREATE TABLE IF NOT EXISTS witnesses (line INTEGER, pony TEXT)",
	"CREATE INDEX IF NOT EXISTS witnesses_pony ON witnesses (pony, line)",
	"CREATE INDEX IF NOT EXISTS lines_day ON lines (day)",
	"CREATE TABLE IF NOT EXISTS summary (key TEXT PRIMARY KEY, text TEXT, through INTEGER)",
	"CREATE TABLE IF NOT EXISTS threads (id INTEGER PRIMARY KEY, pony TEXT, text TEXT, opened INTEGER, closed INTEGER DEFAULT 0)",
	"CREATE INDEX IF NOT EXISTS threads_pony ON threads (pony, closed)",
	"CREATE TABLE IF NOT EXISTS thread_pauses (thread INTEGER PRIMARY KEY, pony TEXT, opened INTEGER, since INTEGER, until_minute INTEGER)",
	"CREATE TABLE IF NOT EXISTS usage (id INTEGER PRIMARY KEY, kind TEXT, input INTEGER, output INTEGER, day INTEGER, minute INTEGER)",
]

var db: Object
var path := ""
var error := ""

static func available() -> bool:
	return ClassDB.class_exists("SQLite")

func open(file_path: String) -> bool:
	close()
	if not available(): error = "SQLite addon missing"; return false
	path = file_path
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(file_path.get_base_dir()))
	db = ClassDB.instantiate("SQLite")
	db.path = file_path
	db.verbosity_level = 0
	if not db.open_db(): error = str(db.error_message); db = null; return false
	db.query("PRAGMA journal_mode=WAL;")
	db.query("PRAGMA synchronous=NORMAL;")
	for statement: String in SCHEMA:
		if not db.query(statement + ";"): error = str(db.error_message); close(); return false
	# Worlds from before 0.0.2 have no cached column in the token ledger (cache reads, 2026-10-25).
	var columns := _rows("PRAGMA table_info(usage);").map(func(row: Dictionary) -> String: return str(row.get("name", "")))
	if "cached" not in columns and not _run("ALTER TABLE usage ADD COLUMN cached INTEGER DEFAULT 0;"): close(); return false
	return true

func is_open() -> bool:
	return db != null

func close() -> void:
	if db != null: db.close_db()
	db = null

func _rows(sql: String, bindings: Array = []) -> Array:
	if db == null: return []
	if not db.query_with_bindings(sql, bindings): error = str(db.error_message); return []
	# query_result is already a deep copy made for this read (gdsqlite get_query_result).
	return db.query_result

func _run(sql: String, bindings: Array = []) -> bool:
	if db == null: return false
	if db.query_with_bindings(sql, bindings): return true
	error = str(db.error_message)
	return false

## One line of the story. kind: "say" (spoken), an event kind ("gift", "day", "outing"...) or
## "brain" (private direction notes; witnesses decide who may ever see it).
func add_line(day: int, minute: int, place: String, kind: String, speaker: String, listener: String, text: String, witnesses: Array) -> int:
	if db == null or text.strip_edges().is_empty(): return 0
	# One commit for the line and its witnesses (a town event has 5 to 20 of them; each statement
	# on its own was a separate commit on the main thread).
	var batched := _run("BEGIN;")
	if not _run("INSERT INTO lines (day, minute, place, kind, speaker, listener, text) VALUES (?, ?, ?, ?, ?, ?, ?);",
			[day, minute, place.left(80), kind.left(40), speaker.left(80), listener.left(80), text.left(3000)]):
		if batched: _run("ROLLBACK;")
		return 0
	var id := int(db.last_insert_rowid)
	var seen := {}
	for who in witnesses:
		var pony := str(who)
		if pony.is_empty() or seen.has(pony): continue
		seen[pony] = true
		_run("INSERT INTO witnesses (line, pony) VALUES (?, ?);", [id, pony])
	if batched: _run("COMMIT;")
	return id

func last_line_id() -> int:
	var rows := _rows("SELECT MAX(id) AS id FROM lines;")
	return int(rows[0].id) if not rows.is_empty() and rows[0].id != null else 0

## Lines this pony witnessed, newest last. `before` limits to ids below it (0 = no limit).
## Asked by witnesses.line (the same number as lines.id), the (pony, line) index gives the newest
## first and the read stops at `limit`. By lines.id every line she ever heard was read and sorted.
func witnessed(pony: String, limit: int, before := 0, kinds: Array = []) -> Array:
	var sql := "SELECT lines.* FROM witnesses JOIN lines ON lines.id = witnesses.line WHERE witnesses.pony = ?"
	var bindings: Array = [pony]
	if before > 0: sql += " AND witnesses.line < ?"; bindings.append(before)
	if not kinds.is_empty():
		sql += " AND lines.kind IN (%s)" % ",".join(kinds.map(func(_k): return "?"))
		bindings.append_array(kinds)
	sql += " ORDER BY witnesses.line DESC LIMIT ?;"
	bindings.append(clampi(limit, 1, 400))
	var rows := _rows(sql, bindings)
	rows.reverse()
	return rows

## Lines this pony witnessed today that are not speech: her day so far. Nothing before the day's first
## line is looked at.
func day_events(pony: String, day: int, limit := 12) -> Array:
	var rows := _rows("SELECT lines.* FROM witnesses JOIN lines ON lines.id = witnesses.line WHERE witnesses.pony = ? AND witnesses.line >= (SELECT MIN(id) FROM lines WHERE day = ?) AND lines.day = ? AND lines.kind NOT IN ('say', 'brain') ORDER BY witnesses.line DESC LIMIT ?;", [pony, day, day, limit])
	rows.reverse()
	return rows

## Older witnessed lines mentioning any of `words`, best (most words matched) first.
## LIKE and NOCASE ignore the case of a-z themselves; lower() made four copies per word and line. The
## score is worked out once per line: lines without a hit sort last and are left out here.
func search(pony: String, words: Array, before: int, limit := 6) -> Array:
	var clauses: Array[String] = []
	var bindings: Array = []
	for word in words.slice(0, 8):
		clauses.append("(CASE WHEN lines.text LIKE ? OR lines.speaker = ? COLLATE NOCASE OR lines.listener = ? COLLATE NOCASE OR lines.place = ? COLLATE NOCASE THEN 1 ELSE 0 END)")
		var w := str(word).to_lower()
		bindings.append_array(["%" + w + "%", w, w, w])
	if clauses.is_empty(): return []
	var score := " + ".join(clauses)
	var sql := "SELECT lines.*, (%s) AS score FROM witnesses JOIN lines ON lines.id = witnesses.line WHERE witnesses.pony = ? AND witnesses.line < ? AND lines.kind != 'brain' ORDER BY score DESC, witnesses.line DESC LIMIT ?;" % score
	bindings.append_array([pony, before, limit])
	var rows := _rows(sql, bindings).filter(func(row: Dictionary) -> bool: return int(row.score) > 0)
	rows.sort_custom(func(a, b): return int(a.id) < int(b.id))
	return rows

## [{line, pony}] of the lines after `after` up to `through`. The only index starts with the pony, so a
## plain question by line read every witness of every line ever written; this asks pony by pony.
func witnesses_between(after: int, through: int) -> Array:
	return _rows("WITH RECURSIVE known(pony) AS (SELECT MIN(pony) FROM witnesses UNION ALL SELECT (SELECT MIN(pony) FROM witnesses WHERE pony > known.pony) FROM known WHERE known.pony IS NOT NULL)"
		+ " SELECT seen.line AS line, seen.pony AS pony FROM known JOIN witnesses AS seen ON seen.pony = known.pony AND seen.line > ? AND seen.line <= ?;", [after, through])

func lines_after(id: int, limit := 2000) -> Array:
	return _rows("SELECT * FROM lines WHERE id > ? AND kind != 'brain' ORDER BY id LIMIT ?;", [id, limit])

## The newest `limit` lines of the given kinds, oldest first (the journal page, world/ui/journal_data.gd).
func lines_of_kinds(kinds: Array, limit := 20000) -> Array:
	if kinds.is_empty(): return []
	var bindings: Array = kinds.duplicate()
	bindings.append(limit)
	var rows := _rows("SELECT * FROM lines WHERE kind IN (%s) ORDER BY id DESC LIMIT ?;" % ",".join(kinds.map(func(_k): return "?")), bindings)
	rows.reverse()
	return rows

func summary(key: String) -> Dictionary:
	var rows := _rows("SELECT text, through FROM summary WHERE key = ?;", [key])
	return {"text": str(rows[0].text), "through": int(rows[0].through)} if not rows.is_empty() else {"text": "", "through": 0}

func summary_keys() -> Array:
	return _rows("SELECT key FROM summary;").map(func(row): return str(row.key))

func set_summary(key: String, text: String, through: int) -> bool:
	return _run("INSERT INTO summary (key, text, through) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET text = excluded.text, through = excluded.through;", [key, text.left(6000), through])

## A thread lasts about one in-game day from when it was first opened (player thread report 2026-10-29:
## one WANT restated every brain turn filled all six slots for ten days and ON YOUR MIND fed it back).
const THREAD_LIFE_MINUTES := 1440
## Words that say nothing about what a thread is about (similar()).
const THREAD_COMMON := ["you", "want", "wants", "soon", "the", "and", "her", "his", "him", "she", "for", "with", "that",
	"this", "about", "from", "into", "will", "what", "anon", "some", "something", "they", "them", "then", "than", "are",
	"was", "has", "have", "get", "got", "now", "still", "again"]

## Only an explicit answer to a witnessed question can pause a topic.
## Keep the current want and its original expiry. The pause is private to
## this pony. Store neither a second copy of the question nor the answer.
const PAUSE_MINUTES := 360
const LATER := ["later","later please","later, please","maybe later","ask me later","ask me again later","some other time","another time","not right now","not now","let's talk about it later"]


static func asks_for_later(raw: String) -> bool:
	var words:=raw.strip_edges().to_lower().replace("’","'")
	while words.ends_with(".") or words.ends_with("!"):words=words.left(-1).strip_edges()
	return words in LATER


func postpone(pony: String, question: String, answer: String, day: int, minute: int) -> int:
	if db==null or pony.is_empty() or day<0 or minute<0 or minute>=1440 or not asks_for_later(answer):return 0
	if not question.strip_edges().ends_with("?") and not question.strip_edges().ends_with("？"):return 0
	var asked:=thread_words(question)
	var paused:=0
	for item: Dictionary in open_threads(pony,6,day,minute):
		var shared:=0
		for word:String in thread_words(item.text):
			if asked.has(word):shared+=1
		if shared<2:continue
		var at:=day*1440+minute
		if _run("INSERT OR REPLACE INTO thread_pauses (thread,pony,opened,since,until_minute) VALUES (?,?,?,?,?);",
				[item.id,pony,item.opened,at,at+PAUSE_MINUTES]):paused+=1
	return paused


## Open threads, newest last. With `now_day` >= 0, threads first opened more than THREAD_LIFE_MINUTES
## before that day/minute are left out; nothing is written, so loading an older save brings them back.
func open_threads(pony: String, limit := 4, now_day := -1, now_minute := 0) -> Array:
	var sql := "SELECT threads.* FROM threads LEFT JOIN lines ON lines.id = threads.opened WHERE threads.pony = ? AND threads.closed = 0"
	var bindings: Array = [pony]
	if now_day >= 0:
		sql += " AND (lines.id IS NULL OR lines.day * 1440 + lines.minute > ?)"
		var at := now_day * 1440 + now_minute
		bindings.append(at - THREAD_LIFE_MINUTES)
		sql += " AND NOT EXISTS (SELECT 1 FROM thread_pauses p WHERE p.thread=threads.id AND p.pony=threads.pony AND p.opened=threads.opened AND p.since<=? AND p.until_minute>?)"
		bindings.append_array([at,at])
	sql += " ORDER BY threads.id DESC LIMIT ?;"
	bindings.append(limit)
	var rows := _rows(sql, bindings)
	rows.reverse()
	return rows

## A restated thread (same pony, similar() text, not yet expired at the `opened` line's time) moves
## to newest with the new wording but keeps its first `opened`, so restating a want neither fills
## the slots with copies nor keeps it alive past THREAD_LIFE_MINUTES (player thread report 2026-10-29).
func add_thread(pony: String, text: String, opened: int) -> int:
	var first := opened
	var at := _rows("SELECT day * 1440 + minute AS t FROM lines WHERE id = ?;", [opened])
	var live: Array = [pony]
	var sql := "SELECT threads.id AS id, threads.text AS text, threads.opened AS opened FROM threads LEFT JOIN lines ON lines.id = threads.opened WHERE threads.pony = ? AND threads.closed = 0"
	if not at.is_empty() and at[0].t != null:
		sql += " AND (lines.id IS NULL OR lines.day * 1440 + lines.minute > ?)"
		live.append(int(at[0].t) - THREAD_LIFE_MINUTES)
	for row: Dictionary in _rows(sql + ";", live):
		if not similar(str(row.text), text): continue
		# A restatement in the very next notes cannot undo "later".
		if not at.is_empty() and at[0].t!=null and not _rows(
				"SELECT 1 FROM thread_pauses WHERE thread=? AND pony=? AND opened=? AND since<=? AND until_minute>?;",
				[row.id,pony,row.opened,at[0].t,at[0].t]).is_empty():return int(row.id)
		if int(row.opened) > 0: first = mini(first, int(row.opened))
		_run("DELETE FROM threads WHERE id = ?;", [int(row.id)])
	if not _run("INSERT INTO threads (pony, text, opened) VALUES (?, ?, ?);", [pony, text.left(400), first]): return 0
	var id := int(db.last_insert_rowid)
	# Old threads fade: a pony keeps her six newest open.
	_run("UPDATE threads SET closed = 1 WHERE pony = ? AND closed = 0 AND id NOT IN (SELECT id FROM threads WHERE pony = ? AND closed = 0 ORDER BY id DESC LIMIT 6);", [pony, pony])
	return id

func close_thread(id: int) -> void:
	_run("UPDATE threads SET closed = 1 WHERE id = ?;", [id])

## Closes this pony's open threads similar() to `text` (a DONE director note); returns how many.
func close_matching(pony: String, text: String) -> int:
	var closed := 0
	for row: Dictionary in _rows("SELECT id, text FROM threads WHERE pony = ? AND closed = 0;", [pony]):
		if similar(str(row.text), text):
			close_thread(int(row.id)); closed += 1
	return closed

## The words a thread is about: lower case, no punctuation, no short or THREAD_COMMON words, a
## plural "s" dropped.
static func thread_words(text: String) -> Dictionary:
	var words := {}
	for raw: String in RegEx.create_from_string("[^a-z0-9]+").sub(text.to_lower(), " ", true).split(" ", false):
		if raw.length() < 3 or raw in THREAD_COMMON: continue
		var word := raw.left(-1) if raw.length() > 4 and raw.ends_with("s") and not raw.ends_with("ss") else raw
		words[word] = true
	return words

## Two thread texts are the same thing when at least half the words of the shorter one, and at
## least two (one when it has a single word), appear in the other.
static func similar(a: String, b: String) -> bool:
	var x := thread_words(a)
	var y := thread_words(b)
	var shorter := mini(x.size(), y.size())
	if shorter == 0: return false
	var shared := 0
	for word: String in x:
		if y.has(word): shared += 1
	return shared >= mini(2, shorter) and shared * 2 >= shorter

func add_usage(kind: String, input: int, output: int, day: int, minute: int, cached := 0) -> void:
	_run("INSERT INTO usage (kind, input, output, day, minute, cached) VALUES (?, ?, ?, ?, ?, ?);", [kind.left(40), input, output, day, minute, cached])

## Per pony, biggest first: witnessed lines and their characters (the Context page).
func pony_totals() -> Array:
	return _rows("SELECT witnesses.pony AS pony, COUNT(*) AS lines, SUM(LENGTH(lines.text)) AS chars FROM witnesses JOIN lines ON lines.id = witnesses.line GROUP BY witnesses.pony ORDER BY chars DESC;")

func line_count() -> int:
	var rows := _rows("SELECT COUNT(*) AS n FROM lines;")
	return int(rows[0].n) if not rows.is_empty() else 0

## {kind: {"calls", "input", "output", "cached"}} plus "all". "input" counts every prompt token sent,
## "cached" the part of it the provider billed as a cache read.
func usage_totals() -> Dictionary:
	var result := {"all": {"calls": 0, "input": 0, "output": 0, "cached": 0}}
	for row: Dictionary in _rows("SELECT kind, COUNT(*) AS calls, SUM(input) AS input, SUM(output) AS output, SUM(cached) AS cached FROM usage GROUP BY kind;"):
		var entry := {"calls": int(row.calls), "input": int(row.input if row.input != null else 0), "output": int(row.output if row.output != null else 0), "cached": int(row.cached if row.get("cached") != null else 0)}
		result[str(row.kind)] = entry
		for field in ["calls", "input", "output", "cached"]: result.all[field] += entry[field]
	return result

## A consistent copy for a save slot (SQLite's own VACUUM INTO; the live file stays open).
func copy_to(destination: String) -> bool:
	if db == null: return false
	var absolute := ProjectSettings.globalize_path(destination)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	if FileAccess.file_exists(destination): DirAccess.rename_absolute(absolute, absolute + ".previous")
	return _run("VACUUM INTO ?;", [absolute])

## The same copy taken on the save worker (performance overhaul 2026-11-21, lane services:
## VACUUM INTO on the main thread was 7 to 11 ms in the autosave frame). copy_source() runs on the
## main thread at the checkpoint moment: a second connection to the journal and its PRAGMA
## data_version. copy_from_source() runs on the worker: VACUUM INTO the pending file, then
## data_version again. Any commit by the game's own connection in between changes it, and the copy
## is reported stale (no file is left), so the caller can redo the save the old way and the pair
## stays exact. The journal is in WAL mode (a reader sees one consistent snapshot while the game
## writes) and the bundled SQLite is built THREADSAFE=1 on every shipped platform.
func copy_source() -> Dictionary:
	if db == null or not available() or path.is_empty(): return {}
	var other: Object = ClassDB.instantiate("SQLite")
	other.path = path
	other.verbosity_level = 0
	if not other.open_db(): return {}
	var version := _data_version(other)
	if version < 0:
		other.close_db()
		return {}
	return {"db": other, "version": version}

## On a worker. 0 = copied and still paired, 1 = stale (the journal changed since copy_source),
## 2 = failed. Always closes the second connection; leaves no file at `destination` unless 0.
static func copy_from_source(source: Dictionary, destination: String) -> int:
	var other: Object = source.get("db")
	if other == null: return 2
	var absolute := ProjectSettings.globalize_path(destination)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	var copied: bool = not FileAccess.file_exists(destination) and other.query_with_bindings("VACUUM INTO ?;", [absolute])
	var version := _data_version(other) if copied else -1
	other.close_db()
	if copied and version == int(source.get("version", -2)): return 0
	if copied and FileAccess.file_exists(destination): DirAccess.remove_absolute(absolute)
	return 1 if copied else 2

static func _data_version(connection: Object) -> int:
	if not connection.query("PRAGMA data_version;"): return -1
	var rows: Array = connection.query_result
	if rows.is_empty() or not rows[0] is Dictionary or (rows[0] as Dictionary).is_empty(): return -1
	return int((rows[0] as Dictionary).values()[0])

## Replace the live journal with a save slot's copy (loading a save).
func restore_from(source: String) -> bool:
	if not FileAccess.file_exists(source): return false
	var live := path
	close()
	var absolute := ProjectSettings.globalize_path(live)
	for suffix in ["-wal", "-shm"]:
		if FileAccess.file_exists(live + suffix): DirAccess.rename_absolute(absolute + suffix, absolute + suffix + ".replaced")
	if FileAccess.file_exists(live): DirAccess.rename_absolute(absolute, absolute + ".replaced")
	if DirAccess.copy_absolute(ProjectSettings.globalize_path(source), absolute) != OK: return false
	return open(live)

## Loading an older save without its own journal copy: forget everything after `through`.
func rollback(through: int) -> void:
	if db == null or through < 0: return
	_run("DELETE FROM witnesses WHERE line > ?;", [through])
	_run("DELETE FROM lines WHERE id > ?;", [through])
	_run("DELETE FROM threads WHERE opened > ?;", [through])
	# A summary written later may know about the forgotten lines: rebuild it from the journal.
	# A pony summary may run ahead of the global mark (cut-off replies): when one is dropped,
	# reset the mark too, or her lines before it would never be summarized again.
	_run("DELETE FROM summary WHERE key = 'through' AND EXISTS (SELECT 1 FROM summary WHERE key LIKE 'pony:%' AND through > ?);", [through])
	_run("DELETE FROM summary WHERE through > ?;", [through])
