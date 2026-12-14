## BaseHydrator: Base class for mirror hydrators providing shared utilities.
extends RefCounted
class_name BaseHydrator

const PathUtils = preload("res://scripts/utils/path_utils.gd")

## Supported archive suffixes ordered so compound extensions match before shorter ones.
const SUPPORTED_ARCHIVE_SUFFIXES: Array[String] = [
	".tar.gz",
	".tar.xz",
	".tgz",
	".AppImage",
	".zip",
]

signal tool_install_started(tool_id: String, version: String)
signal tool_install_progress(tool_id: String, version: String, file_count: int, total_files: int)
signal tool_install_complete(tool_id: String, version: String, success: bool, error_message: String)
signal tool_download_progress(tool_id: String, version: String, bytes_downloaded: int, total_bytes: int)
signal hydration_complete(success: bool, failed_tools: Array)

var scene_tree: SceneTree = null

func _emit_tool_install_started(tool_id: String, version: String) -> void:
	if scene_tree != null:
		call_deferred("_emit_tool_install_started_now", tool_id, version)
	else:
		tool_install_started.emit(tool_id, version)

func _emit_tool_install_started_now(tool_id: String, version: String) -> void:
	tool_install_started.emit(tool_id, version)

func _emit_tool_install_progress(tool_id: String, version: String, file_count: int, total_files: int) -> void:
	if scene_tree != null:
		call_deferred("_emit_tool_install_progress_now", tool_id, version, file_count, total_files)
	else:
		tool_install_progress.emit(tool_id, version, file_count, total_files)

func _emit_tool_install_progress_now(tool_id: String, version: String, file_count: int, total_files: int) -> void:
	tool_install_progress.emit(tool_id, version, file_count, total_files)

func _emit_tool_install_complete(tool_id: String, version: String, success: bool, error_message: String) -> void:
	if scene_tree != null:
		call_deferred("_emit_tool_install_complete_now", tool_id, version, success, error_message)
	else:
		tool_install_complete.emit(tool_id, version, success, error_message)

func _emit_tool_install_complete_now(tool_id: String, version: String, success: bool, error_message: String) -> void:
	tool_install_complete.emit(tool_id, version, success, error_message)

func _emit_hydration_complete(success: bool, failed_tools: Array) -> void:
	if scene_tree != null:
		call_deferred("_emit_hydration_complete_now", success, failed_tools)
	else:
		hydration_complete.emit(success, failed_tools)

func _emit_hydration_complete_now(success: bool, failed_tools: Array) -> void:
	hydration_complete.emit(success, failed_tools)

func _emit_tool_download_progress(tool_id: String, version: String, bytes_downloaded: int, total_bytes: int) -> void:
	if scene_tree != null:
		call_deferred("_emit_tool_download_progress_now", tool_id, version, bytes_downloaded, total_bytes)
	else:
		tool_download_progress.emit(tool_id, version, bytes_downloaded, total_bytes)

func _emit_tool_download_progress_now(tool_id: String, version: String, bytes_downloaded: int, total_bytes: int) -> void:
	tool_download_progress.emit(tool_id, version, bytes_downloaded, total_bytes)

## Copies an archive to a temp path using chunked reads to avoid memory spikes.
## Returns the temp_path on success, or empty string on failure.
func _copy_archive_to_temp(source_path: String, temp_path: String) -> String:
	var source = FileAccess.open(source_path, FileAccess.READ)
	if source == null:
		return ""
	var dest = FileAccess.open(temp_path, FileAccess.WRITE)
	if dest == null:
		source.close()
		return ""
	while not source.eof_reached():
		var chunk = source.get_buffer(1024 * 1024)
		if chunk.size() == 0:
			break
		dest.store_buffer(chunk)
	source.close()
	dest.close()
	return temp_path

## Extracts a known archive suffix from an archive URL or relative path.
## Ignores URL query strings and fragments, and defaults to ".zip" if unknown.
static func extract_archive_suffix(archive_source: String) -> String:
	## Detects the archive extension while ignoring query/fragment URL components.
	var cleaned: String = archive_source.strip_edges()
	var query_idx: int = cleaned.find("?")
	if query_idx != -1:
		cleaned = cleaned.substr(0, query_idx)
	var fragment_idx: int = cleaned.find("#")
	if fragment_idx != -1:
		cleaned = cleaned.substr(0, fragment_idx)

	var lower_cleaned: String = cleaned.to_lower()
	for suffix: String in SUPPORTED_ARCHIVE_SUFFIXES:
		if lower_cleaned.ends_with(suffix.to_lower()):
			return suffix
	return ".zip"

## Resolves a writable temporary directory for archive staging.
func _get_staging_temp_dir() -> String:
	## Returns the OS cache directory or falls back to the user data directory.
	var temp_dir: String = OS.get_cache_dir()
	if temp_dir.is_empty():
		temp_dir = OS.get_user_data_dir()
	return temp_dir

## Builds a contained temporary archive staging path preserving the source suffix.
func _build_staged_archive_path(temp_dir: String, prefix: String, tool_id: String, version: String, archive_source: String) -> String:
	## Constructs a safe temporary staging path inside temp_dir.
	if temp_dir.is_empty() or tool_id.is_empty() or version.is_empty():
		return ""
	var suffix: String = extract_archive_suffix(archive_source)
	var clean_id: String = tool_id.replace("/", "_").replace("\\", "_")
	var clean_ver: String = version.replace("/", "_").replace("\\", "_")
	var safe_name: String = "%s_%s%s" % [clean_id, clean_ver, suffix]
	if safe_name.contains(".."):
		return ""
	var temp_path: String = temp_dir.path_join(prefix + safe_name).simplify_path()
	if not PathUtils.is_path_under_root(temp_path, temp_dir):
		return ""
	return temp_path

## Writes portable ogs_metadata.json into an installed tool directory when executable_path is present.
func _write_tool_metadata(target_library: LibraryManager, tool_id: String, version: String, repo_entry: Dictionary) -> void:
	## Persists repository executable_path metadata inside the extracted library directory.
	if target_library == null or not repo_entry.has("executable_path"):
		return
	var tool_dir: String = target_library.get_tool_path(tool_id, version)
	if tool_dir.is_empty():
		return
	var metadata_path: String = tool_dir.path_join("ogs_metadata.json")
	var file: FileAccess = FileAccess.open(metadata_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"executable_path": repo_entry["executable_path"]}, "  "))
		file.close()
