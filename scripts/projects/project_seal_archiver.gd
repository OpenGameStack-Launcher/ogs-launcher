## ProjectSealArchiver: Builds final sealed archives (.zip on Windows, .tar.gz on Linux) for delivery.

extends RefCounted
class_name ProjectSealArchiver

const OgsLogger = preload("res://scripts/logging/logger.gd")
const TAR_EXECUTABLE: String = "/bin/tar"

var current_archive_path: String = ""
var current_zip_path: String = ""

## Optional host-OS override for testing: func() -> String (defaults to OS.get_name()).
var os_name_provider: Callable = Callable()

## Pluggable command runner for testing: func(exe: String, args: PackedStringArray, on_progress: Callable) -> Dictionary.
var custom_command_runner: Callable = Callable()

## Creates sealed archive (.zip on Windows/non-Linux, .tar.gz on Linux) for project and returns output metadata.
## Parameters:
## project_path (String): Absolute project path to archive
## progress_callback (Callable): Optional callback for progress reporting (phase, current, total)
## cancel_check (Callable): Optional cancellation callback returning bool
## Returns:
## Dictionary: {"success": bool, "cancelled": bool, "errors": Array, "archive_path": String, "zip_path": String, "size_mb": float}
func create_sealed_archive(
	project_path: String,
	progress_callback: Callable = Callable(),
	cancel_check: Callable = Callable()
) -> Dictionary:
	## Packages full project content into a timestamped sealed archive.
	var result: Dictionary = {
		"success": false,
		"cancelled": false,
		"errors": [],
		"archive_path": "",
		"zip_path": "",
		"size_mb": 0.0
	}

	var clean_project_path: String = project_path.trim_suffix("/")
	if clean_project_path.is_empty() or not DirAccess.dir_exists_absolute(clean_project_path):
		result.errors.append("Project directory does not exist for archiving.")
		return result

	var host_os: String = _get_host_os_name()
	var is_linux: bool = (host_os == "Linux")

	var project_name: String = clean_project_path.get_file()
	var parent_path: String = clean_project_path.get_base_dir()
	var timestamp: String = Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
	var archive_ext: String = "tar.gz" if is_linux else "zip"
	var archive_name: String = "%s_Sealed_%s.%s" % [project_name, timestamp, archive_ext]
	var archive_path: String = parent_path.path_join(archive_name) if not parent_path.is_empty() else archive_name
	_set_active_archive_path(archive_path)

	if _is_cancelled(cancel_check):
		_set_active_archive_path("")
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		return result

	if FileAccess.file_exists(archive_path):
		var remove_err: Error = DirAccess.remove_absolute(archive_path)
		if remove_err != OK:
			result.errors.append("Failed to replace existing archive: %s" % error_string(remove_err))
			OgsLogger.error("sealed_archive_replace_failed" if is_linux else "sealed_zip_replace_failed", {
				"component": "sealer",
				"archive_name": archive_name,
				"archive_format": archive_ext,
				"local_path": archive_path,
				"error": error_string(remove_err)
			})
			_set_active_archive_path("")
			return result

	if is_linux:
		return _package_tar_gz(clean_project_path, archive_path, archive_name, progress_callback, cancel_check, result)
	return _package_zip(clean_project_path, archive_path, archive_name, progress_callback, cancel_check, result)

## Backward-compatible entry point delegating to create_sealed_archive().
func create_sealed_zip(
	project_path: String,
	progress_callback: Callable = Callable(),
	cancel_check: Callable = Callable()
) -> Dictionary:
	return create_sealed_archive(project_path, progress_callback, cancel_check)

## Packages project directory as a native Linux .tar.gz archive via /bin/tar.
func _package_tar_gz(
	project_path: String,
	archive_path: String,
	archive_name: String,
	progress_callback: Callable,
	cancel_check: Callable,
	result: Dictionary
) -> Dictionary:
	var files_to_pack: Array[String] = _collect_files_recursive(project_path, true)
	var total_files: int = files_to_pack.size()
	if total_files == 0:
		_notify_progress(progress_callback, "Step 2/2: Creating archive", 0, 0)
	else:
		_notify_progress(progress_callback, "Step 2/2: Creating archive", 0, total_files)

	if _is_cancelled(cancel_check):
		_set_active_archive_path("")
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		return result

	OgsLogger.info("sealed_archive_packaging_start", {
		"component": "sealer",
		"archive_format": "tar.gz",
		"archive_name": archive_name,
		"system_path": project_path,
		"local_path": archive_path,
		"file_count": total_files
	})

	var exec_archive_path: String = archive_path if custom_command_runner.is_valid() else _globalize_if_godot_uri(archive_path)
	var exec_project_path: String = project_path if custom_command_runner.is_valid() else _globalize_if_godot_uri(project_path)

	if exec_archive_path.begins_with("-") or exec_project_path.begins_with("-"):
		_set_active_archive_path("")
		result.errors.append("Unsafe leading dash in archive or project path.")
		OgsLogger.error("sealed_archive_unsafe_path", {
			"component": "sealer",
			"archive_format": "tar.gz",
			"archive_name": archive_name
		})
		return result

	var tar_args: PackedStringArray = PackedStringArray([
		"-czf",
		exec_archive_path,
		"-C",
		exec_project_path,
		"."
	])

	var cmd_res: Dictionary = _run_command(TAR_EXECUTABLE, tar_args, Callable(), cancel_check)
	if bool(cmd_res.get("cancelled", false)) or _is_cancelled(cancel_check):
		_cleanup_partial_archive(archive_path)
		_set_active_archive_path("")
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		OgsLogger.info("sealed_archive_cancelled", {
			"component": "sealer",
			"archive_format": "tar.gz",
			"archive_name": archive_name
		})
		return result

	var exit_code: int = int(cmd_res.get("exit_code", -1))
	if exit_code != 0:
		_cleanup_partial_archive(archive_path)
		_set_active_archive_path("")
		var stderr_text: String = String(cmd_res.get("stderr", "")).strip_edges()
		var err_msg: String = (
			"Failed to create tar.gz archive (exit code %d)" % exit_code
			if stderr_text.is_empty()
			else "Failed to create tar.gz archive: %s" % stderr_text
		)
		result.errors.append(err_msg)
		OgsLogger.error("sealed_archive_failed", {
			"component": "sealer",
			"archive_format": "tar.gz",
			"archive_name": archive_name,
			"exit_code": exit_code
		})
		return result

	if not FileAccess.file_exists(archive_path):
		_set_active_archive_path("")
		result.errors.append("Tar.gz archive was not created")
		OgsLogger.error("sealed_archive_missing_after_create", {
			"component": "sealer",
			"archive_format": "tar.gz",
			"archive_name": archive_name,
			"local_path": archive_path
		})
		return result

	var archive_file: FileAccess = FileAccess.open(archive_path, FileAccess.READ)
	if archive_file == null:
		_cleanup_partial_archive(archive_path)
		_set_active_archive_path("")
		result.errors.append("Failed to read created tar.gz archive")
		OgsLogger.error("sealed_archive_metadata_read_failed", {
			"component": "sealer",
			"archive_format": "tar.gz",
			"archive_name": archive_name,
			"local_path": archive_path,
			"error": error_string(FileAccess.get_open_error())
		})
		return result

	var size_bytes: int = archive_file.get_length()
	archive_file.close()

	_notify_progress(progress_callback, "Step 2/2: Creating archive", total_files, total_files)

	_set_active_archive_path("")
	result.success = true
	result.archive_path = archive_path
	result.zip_path = archive_path
	result.size_mb = size_bytes / (1024.0 * 1024.0)

	OgsLogger.info("sealed_archive_created", {
		"component": "sealer",
		"archive_format": "tar.gz",
		"archive_name": archive_name,
		"local_path": archive_path,
		"size_mb": result.size_mb,
		"file_count": total_files
	})

	return result

## Packages project directory as a ZIP archive via Godot's ZIPPacker (Windows/non-Linux).
func _package_zip(
	project_path: String,
	zip_path: String,
	zip_name: String,
	progress_callback: Callable,
	cancel_check: Callable,
	result: Dictionary
) -> Dictionary:
	var files_to_pack: Array[String] = _collect_files_recursive(project_path, false)
	files_to_pack.sort()

	var total_files: int = files_to_pack.size()
	if total_files == 0:
		_notify_progress(progress_callback, "Step 2/2: Creating ZIP archive", 0, 0)
	else:
		_notify_progress(progress_callback, "Step 2/2: Creating ZIP archive", 0, total_files)

	if _is_cancelled(cancel_check):
		_set_active_archive_path("")
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		return result

	OgsLogger.info("sealed_zip_packaging_start", {
		"component": "sealer",
		"archive_format": "zip",
		"archive_name": zip_name,
		"system_path": project_path,
		"local_path": zip_path,
		"file_count": files_to_pack.size()
	})

	var zipper := ZIPPacker.new()
	var open_error: Error = zipper.open(zip_path)
	if open_error != OK:
		result.errors.append("Failed to create zip archive: %s" % error_string(open_error))
		OgsLogger.error("sealed_zip_open_failed", {
			"component": "sealer",
			"archive_name": zip_name,
			"local_path": zip_path,
			"error": error_string(open_error)
		})
		_set_active_archive_path("")
		return result

	var current_file: int = 0
	var normalized_project_path: String = project_path.replace("\\", "/")
	for abs_file_path: String in files_to_pack:
		if _is_cancelled(cancel_check):
			zipper.close()
			_cleanup_partial_archive(zip_path)
			_set_active_archive_path("")
			result.cancelled = true
			result.errors.append("Seal cancelled by user.")
			return result

		var normalized_abs_path: String = abs_file_path.replace("\\", "/")
		var relative_path: String = normalized_abs_path.trim_prefix(normalized_project_path + "/")
		if relative_path.is_empty():
			continue

		var source_file: FileAccess = FileAccess.open(abs_file_path, FileAccess.READ)
		if source_file == null:
			zipper.close()
			_cleanup_partial_archive(zip_path)
			_set_active_archive_path("")
			result.errors.append("Failed to read file for packaging: %s" % abs_file_path)
			OgsLogger.error("sealed_zip_read_failed", {
				"component": "sealer",
				"file": relative_path,
				"error": error_string(FileAccess.get_open_error())
			})
			return result

		var start_error: Error = zipper.start_file(relative_path)
		if start_error != OK:
			source_file.close()
			zipper.close()
			_cleanup_partial_archive(zip_path)
			_set_active_archive_path("")
			result.errors.append("Failed to add file to zip: %s" % relative_path)
			OgsLogger.error("sealed_zip_start_file_failed", {
				"component": "sealer",
				"file": relative_path,
				"error": error_string(start_error)
			})
			return result

		var chunk_size_limit: int = 1_048_576 # 1 MB
		var remaining: int = source_file.get_length()
		while remaining > 0:
			if _is_cancelled(cancel_check):
				source_file.close()
				zipper.close_file()
				zipper.close()
				_cleanup_partial_archive(zip_path)
				_set_active_archive_path("")
				result.cancelled = true
				result.errors.append("Seal cancelled by user.")
				return result

			var chunk_size: int = mini(remaining, chunk_size_limit)
			var file_bytes: PackedByteArray = source_file.get_buffer(chunk_size)
			var bytes_read: int = file_bytes.size()
			if bytes_read == 0:
				source_file.close()
				zipper.close_file()
				zipper.close()
				_cleanup_partial_archive(zip_path)
				_set_active_archive_path("")
				result.errors.append("Failed to read bytes from file: %s" % relative_path)
				OgsLogger.error("sealed_zip_read_zero_bytes", {
					"component": "sealer",
					"file": relative_path
				})
				return result
			var write_error: Error = zipper.write_file(file_bytes)
			if write_error != OK:
				source_file.close()
				zipper.close_file()
				zipper.close()
				_cleanup_partial_archive(zip_path)
				_set_active_archive_path("")
				result.errors.append("Failed to write file to zip: %s" % relative_path)
				OgsLogger.error("sealed_zip_write_failed", {
					"component": "sealer",
					"file": relative_path,
					"error": error_string(write_error)
				})
				return result
			remaining -= bytes_read

		source_file.close()
		zipper.close_file()
		current_file += 1
		_notify_progress(progress_callback, "Step 2/2: Creating ZIP archive", current_file, total_files)

	zipper.close()

	if not FileAccess.file_exists(zip_path):
		_set_active_archive_path("")
		result.errors.append("Zip archive was not created")
		OgsLogger.error("sealed_zip_missing_after_close", {
			"component": "sealer",
			"archive_name": zip_name,
			"local_path": zip_path
		})
		return result

	var zip_file: FileAccess = FileAccess.open(zip_path, FileAccess.READ)
	if zip_file == null:
		_cleanup_partial_archive(zip_path)
		_set_active_archive_path("")
		result.errors.append("Failed to read created zip archive")
		OgsLogger.error("sealed_zip_metadata_read_failed", {
			"component": "sealer",
			"archive_name": zip_name,
			"local_path": zip_path,
			"error": error_string(FileAccess.get_open_error())
		})
		return result

	var size_bytes: int = zip_file.get_length()
	zip_file.close()
	_set_active_archive_path("")
	result.success = true
	result.archive_path = zip_path
	result.zip_path = zip_path
	result.size_mb = size_bytes / (1024.0 * 1024.0)

	OgsLogger.info("sealed_zip_created", {
		"component": "sealer",
		"archive_format": "zip",
		"archive_name": zip_name,
		"local_path": zip_path,
		"size_mb": result.size_mb,
		"file_count": files_to_pack.size()
	})

	return result

## Recursively collects files under a directory without following symlinked directories.
## Parameters:
## dir_path (String): Absolute directory path to scan
## include_links (bool): If true, counts symlinks as entries without traversing into them
## Returns:
## Array[String]: Absolute file paths
func _collect_files_recursive(dir_path: String, include_links: bool = false) -> Array[String]:
	## Builds a complete file list used by archive packaging without following symlinks.
	var files: Array[String] = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return files

	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if file_name == "." or file_name == "..":
			file_name = dir.get_next()
			continue

		var full_path: String = dir_path.path_join(file_name)
		if dir.is_link(file_name):
			if include_links:
				files.append(full_path)
		elif dir.current_is_dir():
			files.append_array(_collect_files_recursive(full_path, include_links))
		else:
			files.append(full_path)

		file_name = dir.get_next()

	dir.list_dir_end()
	return files

## Executes an external command via custom_command_runner seam or OS.execute_with_pipe.
func _run_command(executable: String, args: PackedStringArray, on_progress: Callable, cancel_check: Callable = Callable()) -> Dictionary:
	if custom_command_runner.is_valid():
		return custom_command_runner.call(executable, args, on_progress)
	return _execute_command(executable, args, on_progress, cancel_check)

## Spawns a non-blocking external process with cooperative cancellation support.
func _execute_command(executable: String, args: PackedStringArray, on_progress: Callable, cancel_check: Callable) -> Dictionary:
	var result_dict: Dictionary = {
		"exit_code": -1,
		"stdout": "",
		"stderr": "",
		"cancelled": false
	}

	var pipe_res: Dictionary = OS.execute_with_pipe(executable, args, false)
	if pipe_res.is_empty() or not pipe_res.has("pid"):
		result_dict["stderr"] = "Failed to spawn process: %s" % executable
		return result_dict

	var pid: int = int(pipe_res["pid"])
	if _is_cancelled(cancel_check):
		if OS.is_process_running(pid):
			OS.kill(pid)
		result_dict["cancelled"] = true
		return result_dict

	var stdio: FileAccess = pipe_res.get("stdio")
	var stderr: FileAccess = pipe_res.get("stderr")
	var stdout_acc: String = ""
	var stderr_acc: String = ""

	while true:
		if _is_cancelled(cancel_check):
			if OS.is_process_running(pid):
				OS.kill(pid)
			result_dict["cancelled"] = true
			break

		var has_data: bool = false
		if stdio != null:
			var out_line: String = stdio.get_line()
			if not out_line.is_empty():
				stdout_acc += out_line + "\n"
				has_data = true

		if stderr != null:
			var err_line: String = stderr.get_line()
			if not err_line.is_empty():
				stderr_acc += err_line + "\n"
				has_data = true
				if on_progress.is_valid():
					on_progress.call(err_line)

		if not has_data:
			if not OS.is_process_running(pid):
				break
			OS.delay_msec(5)

	if stdio != null:
		stdio.close()
	if stderr != null:
		stderr.close()

	result_dict["exit_code"] = OS.get_process_exit_code(pid)
	result_dict["stdout"] = stdout_acc
	result_dict["stderr"] = stderr_acc
	return result_dict

## Updates both active archive path properties consistently.
func _set_active_archive_path(archive_path: String) -> void:
	current_archive_path = archive_path
	current_zip_path = archive_path

## Resolves host OS name via mockable seam or OS.get_name().
func _get_host_os_name() -> String:
	if os_name_provider.is_valid():
		return String(os_name_provider.call())
	return OS.get_name()

## Globalizes Godot virtual URIs (user://, res://) for external OS tools.
static func _globalize_if_godot_uri(path: String) -> String:
	if path.begins_with("user://") or path.begins_with("res://"):
		return ProjectSettings.globalize_path(path)
	return path

## Deletes a partial sealed archive file if present on disk.
static func _cleanup_partial_archive(archive_path: String) -> void:
	if not archive_path.is_empty() and FileAccess.file_exists(archive_path):
		DirAccess.remove_absolute(archive_path)

## Safely invokes progress callback supporting both 2-arg and 3-arg signatures.
static func _notify_progress(callback: Callable, phase: String, current: int, total: int) -> void:
	## Invokes progress callback if valid, forwarding phase, current, and total.
	if not callback.is_valid():
		return
	var arg_count: int = callback.get_argument_count()
	if arg_count == 2:
		callback.call(current, total)
	else:
		callback.call(phase, current, total)

## Checks if cooperative cancellation has been requested.
static func _is_cancelled(cancel_check: Callable) -> bool:
	## Returns true if cancellation callable is provided and evaluates to true.
	return cancel_check.is_valid() and bool(cancel_check.call())


