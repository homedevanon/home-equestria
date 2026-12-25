extends RefCounted
## Waits on the main thread for a background job, without the chance to wait for good.
## The engine runs only a few low-priority jobs at once (30 % of its threads, four of sixteen), and every load in the
## background is one. A job that asks the rendering server something waits until the main thread answers. When
## such jobs hold all the places and the main thread sits in WorkerThreadPool.wait_for_task_completion() for a job behind
## them, nobody ever goes on: a frozen game without an error. ResourceLoader.load_threaded_get() answers while it
## waits (resource_loader.cpp, _ensure_load_progress); this does the same for other jobs.
static func job(id: int) -> Error:
	while not WorkerThreadPool.is_task_completed(id):
		RenderingServer.force_sync()
		OS.delay_usec(100)
	return WorkerThreadPool.wait_for_task_completion(id)
