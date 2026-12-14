## ProjectSealer: Converts a linked project to a sealed, self-contained artifact.
##
## Implements the "Seal for Delivery" protocol: takes a project with linked tools
## from the central library and creates a sealed, offline-ready deliverable.
##
## Workflow:
## 1. Validate project has ogs_stack.json and all required tools exist in library
## 2. Create ./ogs_tools directory and copy tool binaries from library
## 3. Write ogs_config.json with force_offline=true
## 4. Create a sealed archive: [ProjectName]_Sealed_[Date].zip (Windows) or .tar.gz (Linux)
##
## Result Dictionary:
## {
## "success": bool,
## "sealed_archive": String,    # Path to created archive (if success)
## "sealed_zip": String,        # Backward-compatible alias for sealed_archive
## "project_size_mb": float,    # Size of sealed artifact (if success)
## "tools_copied": Array[String], # Tool IDs that were copied
## "errors": Array[String]      # Error messages if failure
## }
##
## Usage:
## var sealer = ProjectSealer.new()
## var result = sealer.seal_project("/path/to/project")
## if result.success:
## print("Sealed: " + result.sealed_archive)
## else:
## print("Error: " + str(result.errors))

extends RefCounted
class_name ProjectSealer

const OgsLogger = preload("res://scripts/logging/logger.gd")
const PathUtils = preload("res://scripts/utils/path_utils.gd")

const SealValidatorScript = preload("res://scripts/projects/project_seal_validator.gd")
const SealToolCopierScript = preload("res://scripts/projects/project_seal_tool_copier.gd")
const SealConfigWriterScript = preload("res://scripts/projects/project_seal_config_writer.gd")
const SealArchiverScript = preload("res://scripts/projects/project_seal_archiver.gd")

var library: LibraryManager
var validator
var copier
var config_writer
var archiver

## Optional host-OS override propagated to copier and archiver for testing: func() -> String.
var os_name_provider: Callable = Callable()

var _cancel_mutex: Mutex = Mutex.new()
var _cancel_requested: bool = false

func _init() -> void:
	library = LibraryManager.new()
	validator = SealValidatorScript.new()
	copier = SealToolCopierScript.new()
	config_writer = SealConfigWriterScript.new()
	archiver = SealArchiverScript.new()

## Signals cancellation to in-progress seal operation.
func request_cancel() -> void:
	## Sets internal cancel flag in a thread-safe manner.
	_cancel_mutex.lock()
	_cancel_requested = true
	_cancel_mutex.unlock()

## Checks whether cancellation has been requested.
func is_cancelled() -> bool:
	## Returns true if cancel was requested on this sealer.
	_cancel_mutex.lock()
	var req: bool = _cancel_requested
	_cancel_mutex.unlock()
	return req

## Checks combined internal and external cancellation conditions.
func _is_cancelled(cancel_check: Callable = Callable()) -> bool:
	if is_cancelled():
		return true
	if cancel_check.is_valid():
		return bool(cancel_check.call())
	return false

## Captures pre-seal state of project directory for safe rollback.
func _capture_pre_seal_snapshot(project_path: String) -> Dictionary:
	var snapshot: Dictionary = {
		"tools_dir_existed": false,
		"pre_existing_tool_subdirs": [] as Array[String],
		"config_existed": false,
		"pre_seal_config_content": ""
	}

	var tools_dir: String = project_path.path_join("ogs_tools")
	if DirAccess.dir_exists_absolute(tools_dir):
		snapshot["tools_dir_existed"] = true
		var dir: DirAccess = DirAccess.open(tools_dir)
		if dir != null:
			dir.list_dir_begin()
			var name: String = dir.get_next()
			while name != "":
				if name != "." and name != "..":
					if dir.is_link(name) or dir.current_is_dir():
						snapshot["pre_existing_tool_subdirs"].append(name)
				name = dir.get_next()
			dir.list_dir_end()

	var config_path: String = project_path.path_join("ogs_config.json")
	if FileAccess.file_exists(config_path):
		snapshot["config_existed"] = true
		var cfg_file: FileAccess = FileAccess.open(config_path, FileAccess.READ)
		if cfg_file != null:
			snapshot["pre_seal_config_content"] = cfg_file.get_as_text()
			cfg_file.close()

	return snapshot

## Rolls back any disk mutations made during sealing.
func _rollback(project_path: String, snapshot: Dictionary, partial_archive_path: String = "") -> void:
	OgsLogger.info("seal_rollback_started", {
		"component": "sealer",
		"system_path": project_path
	})

	# 1. Remove partial sealed archive (.zip or .tar.gz) if present
	if not partial_archive_path.is_empty() and FileAccess.file_exists(partial_archive_path):
		var rm_archive_err: Error = DirAccess.remove_absolute(partial_archive_path)
		if rm_archive_err != OK:
			OgsLogger.warn("seal_rollback_archive_remove_failed", {
				"component": "sealer",
				"archive_name": partial_archive_path.get_file(),
				"local_path": partial_archive_path,
				"error": error_string(rm_archive_err)
			})
	if is_instance_valid(archiver):
		var active_archive_path: String = String(archiver.get("current_archive_path")) if "current_archive_path" in archiver else ""
		var active_zip_path: String = String(archiver.get("current_zip_path")) if "current_zip_path" in archiver else ""
		for active_path: String in [active_archive_path, active_zip_path]:
			if not active_path.is_empty() and FileAccess.file_exists(active_path):
				DirAccess.remove_absolute(active_path)
		if "current_archive_path" in archiver:
			archiver.set("current_archive_path", "")
		if "current_zip_path" in archiver:
			archiver.set("current_zip_path", "")

	# 2. Revert ogs_tools directory without following symlinks
	var tools_dir: String = project_path.path_join("ogs_tools")
	if PathUtils.is_path_under_root(tools_dir, project_path):
		if snapshot.get("tools_dir_existed", false):
			if DirAccess.dir_exists_absolute(tools_dir):
				var pre_existing: Array = snapshot.get("pre_existing_tool_subdirs", [])
				var dir: DirAccess = DirAccess.open(tools_dir)
				if dir != null:
					dir.list_dir_begin()
					var name: String = dir.get_next()
					var dirs_to_remove: Array[String] = []
					var links_or_files_to_remove: Array[String] = []
					while name != "":
						if name != "." and name != "..":
							if not pre_existing.has(name):
								var entry_path: String = tools_dir.path_join(name)
								if dir.is_link(name) or not dir.current_is_dir():
									links_or_files_to_remove.append(entry_path)
								else:
									dirs_to_remove.append(entry_path)
						name = dir.get_next()
					dir.list_dir_end()
					for link_or_file: String in links_or_files_to_remove:
						DirAccess.remove_absolute(link_or_file)
					for sub: String in dirs_to_remove:
						_remove_dir_recursive(sub)
		else:
			if DirAccess.dir_exists_absolute(tools_dir):
				_remove_dir_recursive(tools_dir)

	# 3. Revert ogs_config.json
	var config_path: String = project_path.path_join("ogs_config.json")
	if snapshot.get("config_existed", false):
		var f: FileAccess = FileAccess.open(config_path, FileAccess.WRITE)
		if f != null:
			f.store_string(snapshot.get("pre_seal_config_content", ""))
			f.close()
	else:
		if FileAccess.file_exists(config_path):
			DirAccess.remove_absolute(config_path)

	OgsLogger.info("seal_rollback_completed", {
		"component": "sealer",
		"system_path": project_path
	})

## Recursively deletes a directory and all contained files without following symlinks.
static func _remove_dir_recursive(path: String) -> void:
	if path.is_empty():
		return

	# If path itself is a symlink to a directory, unlink it directly without descending.
	var parent_path: String = path.get_base_dir()
	var entry_name: String = path.get_file()
	if not parent_path.is_empty() and not entry_name.is_empty():
		var parent_dir: DirAccess = DirAccess.open(parent_path)
		if parent_dir != null and parent_dir.is_link(entry_name):
			DirAccess.remove_absolute(path)
			return

	if not DirAccess.dir_exists_absolute(path):
		return

	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return

	dir.list_dir_begin()
	var name: String = dir.get_next()
	while name != "":
		if name != "." and name != "..":
			var item_path: String = path.path_join(name)
			if dir.is_link(name):
				DirAccess.remove_absolute(item_path)
			elif dir.current_is_dir():
				_remove_dir_recursive(item_path)
			else:
				DirAccess.remove_absolute(item_path)
		name = dir.get_next()

	dir.list_dir_end()
	DirAccess.remove_absolute(path)

## Main entry point: seals a project for offline delivery.
## Parameters:
## project_path (String): Absolute path to the project directory
## progress_callback (Callable): Optional callback for progress reporting (phase, current, total)
## cancel_check (Callable): Optional callback returning bool to check for cooperative cancellation
## Returns:
## Dictionary: Seal operation result with success flag and metadata
func seal_project(
	project_path: String,
	progress_callback: Callable = Callable(),
	cancel_check: Callable = Callable()
) -> Dictionary:
	var result: Dictionary = {
		"success": false,
		"cancelled": false,
		"sealed_archive": "",
		"sealed_zip": "",
		"project_size_mb": 0.0,
		"tools_copied": [],
		"errors": []
	}
	
	if project_path.is_empty():
		result.errors.append("Project path cannot be empty")
		OgsLogger.error("seal_project_invalid_path", {
			"component": "sealer",
			"reason": "empty project path"
		})
		return result
	
	# Normalize path
	project_path = project_path.trim_suffix("/")
	
	# Check cancellation before starting
	if _is_cancelled(cancel_check):
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		return result

	# Step 1: Validate project
	OgsLogger.info("seal_project_starting", {
		"component": "sealer",
		"system_path": project_path
	})
	
	var validation: Dictionary = _validate_project(project_path)
	if not validation.success:
		result.errors = validation.errors
		OgsLogger.error("seal_project_validation_failed", {
			"component": "sealer",
			"system_path": project_path,
			"errors": validation.errors
		})
		return result

	var combined_cancel: Callable = func() -> bool:
		return _is_cancelled(cancel_check)

	if combined_cancel.call():
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		return result

	# Capture pre-seal snapshot before any disk modifications
	var snapshot: Dictionary = _capture_pre_seal_snapshot(project_path)

	# Step 2: Copy tools to local ./ogs_tools directory
	var copy_result: Dictionary = _copy_tools_to_local(project_path, validation.manifest, progress_callback, combined_cancel)
	if copy_result.get("cancelled", false) or combined_cancel.call():
		_rollback(project_path, snapshot)
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		OgsLogger.info("seal_project_cancelled_during_copy", {
			"component": "sealer",
			"system_path": project_path
		})
		return result

	if not copy_result.success:
		_rollback(project_path, snapshot)
		result.errors = copy_result.errors
		OgsLogger.error("seal_project_copy_failed", {
			"component": "sealer",
			"system_path": project_path,
			"errors": copy_result.errors
		})
		return result
	
	result.tools_copied = copy_result.tools_copied
	
	# Step 3: Write offline config
	if combined_cancel.call():
		_rollback(project_path, snapshot)
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		return result

	var config_result: Dictionary = _write_offline_config(project_path)
	if not config_result.success:
		_rollback(project_path, snapshot)
		result.errors = config_result.errors
		OgsLogger.error("seal_project_config_failed", {
			"component": "sealer",
			"system_path": project_path,
			"errors": config_result.errors
		})
		return result
	
	# Step 4: Create sealed archive (.zip on Windows, .tar.gz on Linux)
	if combined_cancel.call():
		_rollback(project_path, snapshot)
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		return result

	var archive_result: Dictionary = _create_sealed_zip(project_path, progress_callback, combined_cancel)
	var archive_path: String = String(archive_result.get("archive_path", archive_result.get("zip_path", "")))
	if archive_result.get("cancelled", false) or combined_cancel.call():
		_rollback(project_path, snapshot, archive_path)
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		OgsLogger.info("seal_project_cancelled_during_archiving", {
			"component": "sealer",
			"system_path": project_path
		})
		return result

	if not archive_result.success:
		_rollback(project_path, snapshot, archive_path)
		result.errors = archive_result.errors
		OgsLogger.error("seal_project_archive_failed", {
			"component": "sealer",
			"system_path": project_path,
			"errors": archive_result.errors
		})
		return result
	
	result.success = true
	result.sealed_archive = archive_path
	result.sealed_zip = archive_path
	result.project_size_mb = archive_result.size_mb
	
	OgsLogger.info("seal_project_complete", {
		"component": "sealer",
		"system_path": project_path,
		"local_path": result.sealed_archive,
		"archive_name": result.sealed_archive.get_file(),
		"size_mb": result.project_size_mb,
		"tools_count": result.tools_copied.size()
	})
	
	return result

## Validates that the project exists, has ogs_stack.json, and all required tools are in library.
## Returns: {"success": bool, "errors": Array, "manifest": StackManifest}
func _validate_project(project_path: String) -> Dictionary:
	## Delegates project pre-seal validation to ProjectSealValidator.
	return validator.validate_project(project_path, library)

## Copies all tools from library to project's ./ogs_tools directory.
## Returns: {"success": bool, "cancelled": bool, "errors": Array, "tools_copied": Array}
func _copy_tools_to_local(
	project_path: String,
	manifest: StackManifest,
	progress_callback: Callable = Callable(),
	cancel_check: Callable = Callable()
) -> Dictionary:
	## Delegates library-to-project tool copy operations to ProjectSealToolCopier.
	if os_name_provider.is_valid() and is_instance_valid(copier) and "os_name_provider" in copier:
		var copier_os_cb: Callable = copier.get("os_name_provider") as Callable
		if not copier_os_cb.is_valid():
			copier.set("os_name_provider", os_name_provider)
	return copier.copy_tools_to_local(project_path, manifest, library, progress_callback, cancel_check)

## Writes ogs_config.json with force_offline=true to project root.
## Returns: {"success": bool, "errors": Array}
func _write_offline_config(project_path: String) -> Dictionary:
	## Delegates offline config writing to ProjectSealConfigWriter.
	return config_writer.write_offline_config(project_path)

## Creates a sealed archive (.zip on Windows, .tar.gz on Linux) of the entire project.
## Returns: {"success": bool, "cancelled": bool, "errors": Array, "archive_path": String, "zip_path": String, "size_mb": float}
func _create_sealed_zip(
	project_path: String,
	progress_callback: Callable = Callable(),
	cancel_check: Callable = Callable()
) -> Dictionary:
	## Delegates archive packaging to ProjectSealArchiver.
	if os_name_provider.is_valid() and is_instance_valid(archiver) and "os_name_provider" in archiver:
		var archiver_os_cb: Callable = archiver.get("os_name_provider") as Callable
		if not archiver_os_cb.is_valid():
			archiver.set("os_name_provider", os_name_provider)
	return archiver.create_sealed_zip(project_path, progress_callback, cancel_check)

