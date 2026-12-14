## ToolExtractor: Handles extraction of downloaded tools into the library.
##
## Responsible for validating and unpacking tool archives into
## the Central Library directory ([LIBRARY_ROOT]/[tool_id]/[version]/).
## Supports:
## - .zip archives on all platforms (with Linux 0755 executable permission repair)
## - .tar.gz, .tgz, and .tar.xz tarballs on Linux via /bin/tar after entry inspection
## - .AppImage bundles on Linux via install-time --appimage-extract inside isolated staging
##
## Handles nested archive structures (where tool binaries sit in a single
## top-level wrapper folder) and guards against zip-slip, tar-slip, and
## escaping symlink/hardlink payloads using PathUtils.is_path_under_root().
##
## Usage:
## var extractor := ToolExtractor.new()
## var result: Dictionary = extractor.extract_to_library(
##     "C:/Downloads/godot-4.7.2.zip",
##     "godot",
##     "4.7.2"
## )
## if result["success"]:
##     pass # Tool ready at result["tool_path"]

extends RefCounted
class_name ToolExtractor

const PathUtils = preload("res://scripts/utils/path_utils.gd")
const OgsLogger = preload("res://scripts/logging/logger.gd")

## Path to the system tar binary used on Linux hosts.
const TAR_EXECUTABLE: String = "/bin/tar"

## POSIX 0755 permission mask (rwxr-xr-x) for Linux executables and staged AppImages.
const UNIX_PERMS_0755: int = (
	FileAccess.UNIX_READ_OWNER |
	FileAccess.UNIX_WRITE_OWNER |
	FileAccess.UNIX_EXECUTE_OWNER |
	FileAccess.UNIX_READ_GROUP |
	FileAccess.UNIX_EXECUTE_GROUP |
	FileAccess.UNIX_READ_OTHER |
	FileAccess.UNIX_EXECUTE_OTHER
)

## File extensions recognized as standalone Linux executables or launch scripts.
const LINUX_EXEC_EXTENSIONS: Array[String] = [
	".sh", ".x86_64", ".64", ".x86", ".32", ".bin", ".run", ".appimage"
]

## File extensions that represent libraries, assets, metadata, or docs (never executables).
const NON_EXEC_EXTENSIONS: Array[String] = [
	".so", ".a", ".la", ".pc", ".o", ".pck", ".py", ".gd", ".cs",
	".txt", ".md", ".json", ".xml", ".cfg", ".ini", ".png", ".svg",
	".jpg", ".jpeg", ".gif", ".webp", ".ico", ".desktop", ".mo", ".po",
	".zip", ".tar", ".gz", ".xz", ".tgz", ".dll", ".exe", ".bat",
	".cmd", ".ps1", ".html", ".css", ".js", ".yml", ".yaml", ".toml",
	".csv", ".log", ".tscn", ".tres", ".import", ".uid"
]

## Extensionless documentation filenames that should not be treated as binaries.
const NON_EXEC_DOC_NAMES: Array[String] = [
	"readme", "license", "copying", "authors", "changelog", "notice", "credits", "makefile"
]

## Error codes for extraction failures.
enum ExtractionError {
	SUCCESS = 0,
	SOURCE_NOT_FOUND = 1,
	INVALID_ARCHIVE = 2,
	EXTRACTION_FAILED = 3,
	CLEANUP_FAILED = 4,
	INVALID_PARAMETERS = 5,
}

var path_resolver: PathResolver

## Optional host-OS override for testing: func() -> String (defaults to OS.get_name()).
var os_name_provider: Callable = Callable()

## Pluggable command runner for testing: func(exe: String, args: PackedStringArray, on_progress: Callable) -> Dictionary.
var custom_command_runner: Callable = Callable()

## Pluggable permission setter for testing: func(path: String, permissions: int) -> int.
var custom_permission_setter: Callable = Callable()

func _init() -> void:
	## Initializes ToolExtractor with a default PathResolver instance.
	path_resolver = PathResolver.new()

## Extracts a tool archive to the Central Library.
##
## Parameters:
## archive_path (String): Full path to the archive file (.zip, .tar.gz, .tgz, .tar.xz, .AppImage)
## tool_id (String): Tool identifier (e.g., "godot")
## version (String): Version string (e.g., "4.7.2")
## is_cancelled_callback (Callable): Optional callback returning bool to signal cooperative cancellation
## progress_callback (Callable): Optional callback receiving (completed: int, total: int)
##
## Returns:
## Dictionary: {
## "success": bool,
## "error_code": int,
## "error_message": String,
## "tool_path": String (set if success),
## "extracted_files": int (count of files extracted)
## }
func extract_to_library(archive_path: String, tool_id: String, version: String, is_cancelled_callback: Callable = Callable(), progress_callback: Callable = Callable()) -> Dictionary:
	var result: Dictionary = {
		"success": false,
		"error_code": ExtractionError.INVALID_PARAMETERS,
		"error_message": "",
		"tool_path": "",
		"extracted_files": 0
	}

	# Validate required parameters and reject traversal in tool_id/version
	if archive_path.is_empty() or tool_id.is_empty() or version.is_empty():
		result["error_message"] = "Missing required parameters"
		OgsLogger.error("extraction_failed", {
			"component": "library",
			"reason": "invalid parameters",
			"tool_id": tool_id,
			"version": version
		})
		return result

	if _has_unsafe_identifier_chars(tool_id) or _has_unsafe_identifier_chars(version):
		result["error_message"] = "Invalid characters in tool identifier or version"
		OgsLogger.error("extraction_failed", {
			"component": "library",
			"reason": "unsafe tool_id or version"
		})
		return result

	# Check archive exists
	if not FileAccess.file_exists(archive_path):
		result["error_code"] = ExtractionError.SOURCE_NOT_FOUND
		result["error_message"] = "Archive file not found: %s" % archive_path
		OgsLogger.error("extraction_failed", {
			"component": "library",
			"reason": "archive not found",
			"local_path": archive_path,
			"archive_name": archive_path.get_file(),
			"tool_id": tool_id,
			"version": version
		})
		return result

	# Validate archive format and host OS compatibility before touching library directories
	var validation: Dictionary = validate_archive(archive_path)
	if not bool(validation.get("valid", false)):
		result["error_code"] = ExtractionError.INVALID_ARCHIVE
		result["error_message"] = String(validation.get("error", "Invalid archive"))
		OgsLogger.error("extraction_failed", {
			"component": "library",
			"reason": result["error_message"],
			"local_path": archive_path,
			"archive_name": archive_path.get_file(),
			"tool_id": tool_id,
			"version": version
		})
		return result

	var archive_format: String = detect_archive_format(archive_path)
	OgsLogger.debug("archive_format_detected", {
		"component": "library",
		"tool_id": tool_id,
		"version": version,
		"archive_format": archive_format
	})

	# Check early cancellation before creating directories
	if _is_cancelled(is_cancelled_callback):
		result["error_code"] = ExtractionError.EXTRACTION_FAILED
		result["error_message"] = "Extraction cancelled"
		OgsLogger.info("extraction_cancelled", {
			"component": "library",
			"tool_id": tool_id,
			"version": version,
			"archive_format": archive_format
		})
		return result

	# Get and validate target directory containment under library root
	var library_root: String = path_resolver.get_library_root()
	var target_dir: String = path_resolver.get_tool_path(tool_id, version)
	if target_dir.is_empty() or library_root.is_empty():
		result["error_code"] = ExtractionError.INVALID_PARAMETERS
		result["error_message"] = "Failed to resolve target directory"
		OgsLogger.error("extraction_failed", {
			"component": "library",
			"reason": "path resolution failed",
			"tool_id": tool_id,
			"version": version,
			"archive_format": archive_format
		})
		return result

	if target_dir.simplify_path() == library_root.simplify_path() or not PathUtils.is_path_under_root(target_dir, library_root):
		result["error_code"] = ExtractionError.INVALID_PARAMETERS
		result["error_message"] = "Resolved target directory escapes library root"
		OgsLogger.error("extraction_failed", {
			"component": "library",
			"reason": "target escapes library root",
			"tool_id": tool_id,
			"version": version,
			"archive_format": archive_format
		})
		return result

	var target_existed_before: bool = DirAccess.dir_exists_absolute(target_dir)
	if not target_existed_before:
		var mkdir_err: Error = DirAccess.make_dir_recursive_absolute(target_dir)
		if mkdir_err != OK:
			result["error_code"] = ExtractionError.EXTRACTION_FAILED
			result["error_message"] = "Failed to create target directory"
			OgsLogger.error("extraction_failed", {
				"component": "library",
				"reason": "mkdir failed",
				"system_path": target_dir,
				"tool_id": tool_id,
				"version": version,
				"archive_format": archive_format
			})
			return result

	OgsLogger.info("extraction_started", {
		"component": "library",
		"tool_id": tool_id,
		"version": version,
		"archive_format": archive_format
	})

	var extraction_result: Dictionary
	match archive_format:
		"zip":
			extraction_result = _extract_zip(archive_path, target_dir, is_cancelled_callback, progress_callback, tool_id, version)
		"tar.gz", "tgz", "tar.xz":
			extraction_result = _extract_tar(archive_path, target_dir, archive_format, tool_id, version, is_cancelled_callback, progress_callback)
		"AppImage":
			extraction_result = _extract_appimage(archive_path, target_dir, tool_id, version, is_cancelled_callback, progress_callback)
		_:
			extraction_result = {"success": false, "error": "Unsupported archive format", "file_count": 0}

	if not bool(extraction_result.get("success", false)):
		if not target_existed_before and DirAccess.dir_exists_absolute(target_dir) and _is_dir_empty(target_dir):
			DirAccess.remove_absolute(target_dir)

		var err_text: String = String(extraction_result.get("error", "Extraction failed"))
		if err_text == "cancelled":
			result["error_code"] = ExtractionError.EXTRACTION_FAILED
			result["error_message"] = "Extraction cancelled"
			OgsLogger.info("extraction_cancelled", {
				"component": "library",
				"tool_id": tool_id,
				"version": version,
				"archive_format": archive_format
			})
			return result

		result["error_code"] = ExtractionError.EXTRACTION_FAILED
		result["error_message"] = err_text
		OgsLogger.error("extraction_failed", {
			"component": "library",
			"reason": err_text,
			"local_path": archive_path,
			"archive_name": archive_path.get_file(),
			"tool_id": tool_id,
			"version": version,
			"archive_format": archive_format
		})
		return result

	# Try to clean up the source archive
	var cleanup_err: Error = _cleanup_archive(archive_path)
	if cleanup_err != OK:
		OgsLogger.warn("archive_cleanup_failed", {
			"component": "library",
			"local_path": archive_path,
			"archive_name": archive_path.get_file(),
			"tool_id": tool_id,
			"version": version,
			"archive_format": archive_format
		})
		# Not a fatal error; log and continue

	result["success"] = true
	result["error_code"] = ExtractionError.SUCCESS
	result["tool_path"] = target_dir
	result["extracted_files"] = int(extraction_result.get("file_count", 0))

	OgsLogger.info("tool_extracted", {
		"component": "library",
		"tool_id": tool_id,
		"version": version,
		"archive_format": archive_format,
		"system_path": target_dir,
		"file_count": result["extracted_files"]
	})

	return result

## Validates that an archive exists and uses a supported format for the active host OS.
## Accepts .zip on all platforms, and .tar.gz, .tgz, .tar.xz, and .AppImage on Linux.
## Parameters:
## archive_path (String): Path to file to validate
## Returns:
## Dictionary: {"valid": bool, "error": String}
func validate_archive(archive_path: String) -> Dictionary:
	if archive_path.is_empty() or not FileAccess.file_exists(archive_path):
		return {"valid": false, "error": "File not found"}

	var fmt: String = detect_archive_format(archive_path)
	if fmt.is_empty():
		return {"valid": false, "error": "Unsupported archive format"}

	if fmt == "zip":
		return {"valid": true, "error": ""}

	if _get_host_os_name() == "Linux":
		return {"valid": true, "error": ""}

	return {"valid": false, "error": "Archive format '.%s' is only supported on Linux" % fmt}

## Detects the canonical archive format from a filename or path.
## Checks compound extensions (.tar.gz, .tar.xz) before shorter extensions.
## Returns "zip", "tar.gz", "tgz", "tar.xz", "AppImage", or "" if unsupported.
static func detect_archive_format(archive_path: String) -> String:
	var lower_path: String = archive_path.strip_edges().to_lower()
	if lower_path.is_empty():
		return ""
	if lower_path.ends_with(".tar.gz"):
		return "tar.gz"
	if lower_path.ends_with(".tar.xz"):
		return "tar.xz"
	if lower_path.ends_with(".tgz"):
		return "tgz"
	if lower_path.ends_with(".appimage"):
		return "AppImage"
	if lower_path.ends_with(".zip"):
		return "zip"
	return ""

## Parses a single line from `tar -tvf` verbose output.
## Supports both GNU tar ISO dates and BSD tar month-day dates, and handles
## symlinks (`-> target`) and hardlinks (`link to target` or `-> target`).
static func parse_tar_listing_line(line: String) -> Dictionary:
	var raw_line: String = line.trim_suffix("\r")
	if raw_line.strip_edges().is_empty():
		return {"empty": true, "valid": true, "type": "", "raw_path": "", "link_target": "", "error": ""}

	var gnu_regex := RegEx.new()
	gnu_regex.compile("^\\s*([bcdlpshD\\-])[rwxstST\\-]{9}[.+]?\\s+.*?\\s+\\d{4}-\\d{2}-\\d{2}\\s+\\d{2}:\\d{2}(?::\\d{2}(?:\\.\\d+)?)?\\s+(.+)$")
	var match_res: RegExMatch = gnu_regex.search(raw_line)
	if match_res == null:
		var bsd_regex := RegEx.new()
		bsd_regex.compile("^\\s*([bcdlpshD\\-])[rwxstST\\-]{9}[.+]?\\s+.*?\\s+[A-Z][a-z]{2}\\s+\\d{1,2}\\s+(?:\\d{4}|\\d{2}:\\d{2})\\s+(.+)$")
		match_res = bsd_regex.search(raw_line)

	if match_res == null:
		return {"empty": false, "valid": false, "type": "", "raw_path": "", "link_target": "", "error": "Unrecognized tar listing entry"}

	var entry_type: String = match_res.get_string(1)
	var payload: String = match_res.get_string(2)

	if entry_type != "-" and entry_type != "d" and entry_type != "l" and entry_type != "h":
		return {"empty": false, "valid": false, "type": entry_type, "raw_path": "", "link_target": "", "error": "Disallowed tar entry type '%s'" % entry_type}

	var entry_path: String = payload
	var link_target: String = ""

	if entry_type == "l":
		var arrow_idx: int = payload.find(" -> ")
		if arrow_idx == -1:
			return {"empty": false, "valid": false, "type": entry_type, "raw_path": "", "link_target": "", "error": "Malformed symlink entry in tar listing"}
		entry_path = payload.substr(0, arrow_idx)
		link_target = payload.substr(arrow_idx + 4)
	elif entry_type == "h":
		var h_arrow_idx: int = payload.find(" -> ")
		if h_arrow_idx != -1:
			entry_path = payload.substr(0, h_arrow_idx)
			link_target = payload.substr(h_arrow_idx + 4)
		else:
			var link_to_idx: int = payload.find(" link to ")
			if link_to_idx == -1:
				return {"empty": false, "valid": false, "type": entry_type, "raw_path": "", "link_target": "", "error": "Malformed hardlink entry in tar listing"}
			entry_path = payload.substr(0, link_to_idx)
			link_target = payload.substr(link_to_idx + 9)

	return {
		"empty": false,
		"valid": true,
		"type": entry_type,
		"raw_path": entry_path,
		"link_target": link_target,
		"error": ""
	}

## Inspects and security-validates the complete output of `tar -tvf` before extraction.
## Rejects empty paths, absolute paths, drive colons, `..` traversal segments,
## disallowed special file types, escaping symlinks/hardlinks, and PathUtils root escapes.
## Also computes common wrapper directory stripping (`--strip-components`).
static func inspect_and_validate_tar_listing(listing_output: String, target_dir: String) -> Dictionary:
	var invalid_res: Dictionary = {
		"valid": false,
		"error": "",
		"root_prefix": "",
		"strip_components": 0,
		"file_count": 0,
		"entries": []
	}

	if target_dir.strip_edges().is_empty():
		invalid_res["error"] = "Target directory cannot be empty"
		return invalid_res

	var entries: Array[Dictionary] = []
	var non_root_paths: Array[String] = []
	var lines: PackedStringArray = listing_output.split("\n")

	for line: String in lines:
		var parsed: Dictionary = parse_tar_listing_line(line)
		if bool(parsed.get("empty", false)):
			continue
		if not bool(parsed.get("valid", false)):
			invalid_res["error"] = String(parsed.get("error", "Invalid tar listing entry"))
			return invalid_res

		var raw_path: String = String(parsed["raw_path"])
		var entry_type: String = String(parsed["type"])
		var link_target: String = String(parsed["link_target"])

		if raw_path.is_empty():
			invalid_res["error"] = "Empty path in tar archive"
			return invalid_res
		if raw_path.begins_with("/") or raw_path.begins_with("\\"):
			invalid_res["error"] = "Absolute path disallowed in tar archive"
			return invalid_res
		if raw_path.find(":") != -1:
			invalid_res["error"] = "Drive colon disallowed in tar archive path"
			return invalid_res

		var slash_path: String = raw_path.replace("\\", "/")
		for part: String in slash_path.split("/"):
			if part == "..":
				invalid_res["error"] = "Path traversal segment '..' disallowed in tar archive"
				return invalid_res

		var dot_prefix_count: int = 0
		var norm_path: String = slash_path
		if slash_path == "." or slash_path == "./":
			norm_path = ""
			dot_prefix_count = 1
		else:
			while norm_path.begins_with("./"):
				norm_path = norm_path.substr(2)
				dot_prefix_count += 1
			if norm_path == "." or norm_path.is_empty():
				norm_path = ""

		if entry_type == "d" and not norm_path.is_empty() and not norm_path.ends_with("/"):
			norm_path += "/"
		elif entry_type == "l" and norm_path.ends_with("/"):
			norm_path = norm_path.trim_suffix("/")

		entries.append({
			"type": entry_type,
			"raw_path": raw_path,
			"norm_path": norm_path,
			"dot_prefix_count": dot_prefix_count,
			"link_target": link_target
		})
		if not norm_path.is_empty():
			non_root_paths.append(norm_path)

	if entries.is_empty() or non_root_paths.is_empty():
		invalid_res["error"] = "Archive contains no extractable entries"
		return invalid_res

	var root_prefix: String = _compute_common_root_prefix(non_root_paths)
	var strip_components: int = 0
	if not root_prefix.is_empty():
		var expected_dots: int = -1
		var uniform_dots: bool = true
		for entry: Dictionary in entries:
			if String(entry["norm_path"]).is_empty():
				continue
			var dots: int = int(entry["dot_prefix_count"])
			if expected_dots == -1:
				expected_dots = dots
			elif expected_dots != dots:
				uniform_dots = false
				break
		if uniform_dots and expected_dots >= 0:
			strip_components = expected_dots + 1
		else:
			root_prefix = ""

	var file_count: int = 0
	for entry: Dictionary in entries:
		var norm_path: String = String(entry["norm_path"])
		var entry_type: String = String(entry["type"])
		var link_target: String = String(entry["link_target"])

		if norm_path.is_empty():
			if entry_type == "l" or entry_type == "h":
				invalid_res["error"] = "Tar link cannot target archive root"
				return invalid_res
			continue

		var pre_strip_path: String = target_dir.path_join(norm_path).simplify_path()
		if not PathUtils.is_path_under_root(pre_strip_path, target_dir):
			invalid_res["error"] = "Archive path escapes target directory"
			return invalid_res

		var rel_path: String = norm_path
		if strip_components > 0 and not root_prefix.is_empty() and rel_path.begins_with(root_prefix):
			rel_path = rel_path.substr(root_prefix.length())

		if rel_path.is_empty() or rel_path == "/":
			if entry_type == "l" or entry_type == "h":
				invalid_res["error"] = "Tar link cannot replace target root directory"
				return invalid_res
			continue

		var output_path: String = target_dir.path_join(rel_path).simplify_path()
		if not PathUtils.is_path_under_root(output_path, target_dir):
			invalid_res["error"] = "Archive path escapes target directory"
			return invalid_res

		if entry_type == "l":
			var link_dir: String = output_path.trim_suffix("/").get_base_dir()
			if not _is_tar_symlink_target_safe(link_dir, link_target, target_dir):
				invalid_res["error"] = "Tar symlink escapes target directory"
				return invalid_res
		elif entry_type == "h":
			if not _is_tar_hardlink_target_safe(link_target, root_prefix, strip_components, target_dir):
				invalid_res["error"] = "Tar hardlink escapes target directory"
				return invalid_res

		if entry_type != "d":
			file_count += 1

	return {
		"valid": true,
		"error": "",
		"root_prefix": root_prefix,
		"strip_components": strip_components,
		"file_count": file_count,
		"entries": entries
	}

## Returns true if a file should receive Unix 0755 executable permissions on Linux.
## Matches explicit script/binary extensions (.sh, .x86_64, .64, etc.) and
## extensionless binary names while skipping known libraries, docs, and asset files.
static func is_linux_executable_candidate(file_path: String) -> bool:
	var file_name: String = file_path.get_file()
	if file_name.is_empty() or file_name.begins_with("."):
		return false

	var lower_name: String = file_name.to_lower()
	for exec_ext: String in LINUX_EXEC_EXTENSIONS:
		if lower_name.ends_with(exec_ext):
			return true

	if lower_name.contains(".so."):
		return false

	for non_exec_ext: String in NON_EXEC_EXTENSIONS:
		if lower_name.ends_with(non_exec_ext):
			return false

	if lower_name in NON_EXEC_DOC_NAMES:
		return false

	return true

# Private helper: extract zip using ZIPReader and restore Linux permissions if applicable
func _extract_zip(archive_path: String, _target_dir: String, is_cancelled_callback: Callable = Callable(), progress_callback: Callable = Callable(), tool_id: String = "", version: String = "") -> Dictionary:
	var result: Dictionary = {
		"success": false,
		"error": "",
		"file_count": 0
	}

	var reader := ZIPReader.new()
	var open_err: Error = reader.open(archive_path)
	if open_err != OK:
		result["error"] = "Failed to open archive"
		return result

	var files: PackedStringArray = reader.get_files()
	if files.is_empty():
		reader.close()
		result["error"] = "Archive contains no files"
		return result

	var normalized_files: Array[String] = []
	for file_path: String in files:
		normalized_files.append(String(file_path).replace("\\", "/"))

	var root_prefix: String = _compute_common_root_prefix(normalized_files)
	var file_count: int = 0
	var total_files: int = normalized_files.size()
	for file_path: String in normalized_files:
		if _is_cancelled(is_cancelled_callback):
			reader.close()
			result["error"] = "cancelled"
			return result

		if not _is_safe_zip_path(file_path):
			reader.close()
			OgsLogger.warn("zip_traversal_rejected", {
				"component": "library",
				"tool_id": tool_id,
				"version": version,
				"archive_format": "zip",
				"reason": "unsafe path in archive"
			})
			result["error"] = "Unsafe path in archive"
			return result

		var relative: String = file_path
		if not root_prefix.is_empty() and relative.begins_with(root_prefix):
			relative = relative.substr(root_prefix.length())
		if relative.is_empty():
			continue

		var output_path: String = _target_dir.path_join(relative).simplify_path()
		if not PathUtils.is_path_under_root(output_path, _target_dir):
			reader.close()
			OgsLogger.warn("zip_traversal_rejected", {
				"component": "library",
				"tool_id": tool_id,
				"version": version,
				"archive_format": "zip",
				"reason": "archive path escapes target directory"
			})
			result["error"] = "Archive path escapes target directory"
			return result

		if relative.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(output_path)
			continue

		var parent_dir: String = output_path.get_base_dir()
		if not DirAccess.dir_exists_absolute(parent_dir):
			DirAccess.make_dir_recursive_absolute(parent_dir)

		var data: PackedByteArray = reader.read_file(file_path)
		var out_file: FileAccess = FileAccess.open(output_path, FileAccess.WRITE)
		if out_file == null:
			reader.close()
			result["error"] = "Failed to write extracted file"
			return result
		out_file.store_buffer(data)
		out_file.close()
		file_count += 1

		if progress_callback.is_valid():
			progress_callback.call(file_count, total_files)

	reader.close()

	if _get_host_os_name() == "Linux":
		_apply_linux_zip_permissions(_target_dir, tool_id, version)

	result["success"] = true
	result["file_count"] = file_count
	return result

# Private helper: inspect and extract .tar.gz / .tgz / .tar.xz archives via /bin/tar
func _extract_tar(archive_path: String, target_dir: String, archive_format: String, tool_id: String, version: String, is_cancelled_callback: Callable = Callable(), progress_callback: Callable = Callable()) -> Dictionary:
	var result: Dictionary = {
		"success": false,
		"error": "",
		"file_count": 0
	}

	if _is_cancelled(is_cancelled_callback):
		result["error"] = "cancelled"
		return result

	var list_args: PackedStringArray = PackedStringArray(["-tvf", archive_path])
	var list_res: Dictionary = _run_command(TAR_EXECUTABLE, list_args, Callable(), is_cancelled_callback)
	if bool(list_res.get("cancelled", false)) or _is_cancelled(is_cancelled_callback):
		result["error"] = "cancelled"
		return result

	var list_exit: int = int(list_res.get("exit_code", -1))
	if list_exit != 0:
		var list_err: String = String(list_res.get("stderr", "")).strip_edges()
		OgsLogger.error("tar_inspection_failed", {
			"component": "library",
			"tool_id": tool_id,
			"version": version,
			"archive_format": archive_format,
			"exit_code": list_exit
		})
		result["error"] = "Failed to inspect tar archive" if list_err.is_empty() else "Failed to inspect tar archive: %s" % list_err
		return result

	var inspection: Dictionary = inspect_and_validate_tar_listing(String(list_res.get("stdout", "")), target_dir)
	if not bool(inspection.get("valid", false)):
		var reject_reason: String = String(inspection.get("error", "Unsafe tar archive"))
		OgsLogger.warn("tar_security_rejected", {
			"component": "library",
			"tool_id": tool_id,
			"version": version,
			"archive_format": archive_format,
			"reason": reject_reason
		})
		result["error"] = reject_reason
		return result

	if _is_cancelled(is_cancelled_callback):
		result["error"] = "cancelled"
		return result

	var total_files: int = int(inspection.get("file_count", 0))
	var strip_components: int = int(inspection.get("strip_components", 0))

	if progress_callback.is_valid():
		progress_callback.call(0, total_files)

	var extract_args: PackedStringArray = PackedStringArray([
		"-xf", archive_path,
		"-C", target_dir,
		"--no-same-owner"
	])
	if strip_components > 0:
		extract_args.append("--strip-components=%d" % strip_components)

	var extract_res: Dictionary = _run_command(TAR_EXECUTABLE, extract_args, Callable(), is_cancelled_callback)
	if bool(extract_res.get("cancelled", false)) or _is_cancelled(is_cancelled_callback):
		result["error"] = "cancelled"
		return result

	var extract_exit: int = int(extract_res.get("exit_code", -1))
	if extract_exit != 0:
		var extract_err: String = String(extract_res.get("stderr", "")).strip_edges()
		result["error"] = "Failed to extract tar archive" if extract_err.is_empty() else "Failed to extract tar archive: %s" % extract_err
		return result

	if progress_callback.is_valid():
		progress_callback.call(total_files, total_files)

	result["success"] = true
	result["file_count"] = total_files
	return result

# Private helper: unpack .AppImage at install time via --appimage-extract in an isolated staging dir
func _extract_appimage(archive_path: String, target_dir: String, tool_id: String, version: String, is_cancelled_callback: Callable = Callable(), progress_callback: Callable = Callable()) -> Dictionary:
	var result: Dictionary = {
		"success": false,
		"error": "",
		"file_count": 0
	}

	if _is_cancelled(is_cancelled_callback):
		result["error"] = "cancelled"
		return result

	var clean_target: String = target_dir.simplify_path()
	var staging_name: String = ".ogs_appimage_staging_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var staging_dir: String = clean_target.path_join(staging_name).simplify_path()

	if staging_dir == clean_target or not PathUtils.is_path_under_root(staging_dir, clean_target):
		result["error"] = "AppImage staging directory escapes target directory"
		return result

	var mkdir_err: Error = DirAccess.make_dir_recursive_absolute(staging_dir)
	if mkdir_err != OK:
		result["error"] = "Failed to create AppImage staging directory"
		return result

	var safe_filename: String = _sanitize_appimage_filename(archive_path.get_file())
	var staged_appimage: String = staging_dir.path_join(safe_filename).simplify_path()
	if staged_appimage == staging_dir or not PathUtils.is_path_under_root(staged_appimage, staging_dir) or not PathUtils.is_path_under_root(staged_appimage, clean_target):
		_safe_remove_directory(staging_dir, clean_target)
		result["error"] = "Staged AppImage path escapes staging directory"
		return result

	var copy_status: String = _copy_file_chunked(archive_path, staged_appimage, is_cancelled_callback)
	if copy_status == "cancelled":
		_safe_remove_directory(staging_dir, clean_target)
		result["error"] = "cancelled"
		return result
	if copy_status != "ok":
		_safe_remove_directory(staging_dir, clean_target)
		result["error"] = copy_status
		return result

	var chmod_err: int = _set_unix_permissions(staged_appimage, UNIX_PERMS_0755)
	if chmod_err != OK:
		if custom_permission_setter.is_valid() or OS.get_name() == "Linux":
			_safe_remove_directory(staging_dir, clean_target)
			result["error"] = "Failed to set executable permissions on staged AppImage"
			return result
		OgsLogger.warn("unix_permission_update_failed", {
			"component": "library",
			"tool_id": tool_id,
			"version": version,
			"archive_format": "AppImage",
			"local_path": staged_appimage,
			"error_code": chmod_err
		})

	if _is_cancelled(is_cancelled_callback):
		_safe_remove_directory(staging_dir, clean_target)
		result["error"] = "cancelled"
		return result

	if progress_callback.is_valid():
		progress_callback.call(0, 1)

	var extract_args: PackedStringArray = PackedStringArray(["--appimage-extract"])
	var cmd_res: Dictionary = _run_command(staged_appimage, extract_args, Callable(), is_cancelled_callback, staging_dir)
	if bool(cmd_res.get("cancelled", false)) or _is_cancelled(is_cancelled_callback):
		_safe_remove_directory(staging_dir, clean_target)
		result["error"] = "cancelled"
		return result

	var cmd_exit: int = int(cmd_res.get("exit_code", -1))
	if cmd_exit != 0:
		var cmd_err: String = String(cmd_res.get("stderr", "")).strip_edges()
		_safe_remove_directory(staging_dir, clean_target)
		result["error"] = "Failed to extract AppImage" if cmd_err.is_empty() else "Failed to extract AppImage: %s" % cmd_err
		return result

	var squashfs_root: String = staging_dir.path_join("squashfs-root").simplify_path()
	if squashfs_root == staging_dir or not PathUtils.is_path_under_root(squashfs_root, staging_dir) or not PathUtils.is_path_under_root(squashfs_root, clean_target):
		_safe_remove_directory(staging_dir, clean_target)
		result["error"] = "AppImage squashfs-root path escapes staging directory"
		return result

	if not DirAccess.dir_exists_absolute(squashfs_root):
		_safe_remove_directory(staging_dir, clean_target)
		result["error"] = "AppImage extraction did not produce squashfs-root directory"
		return result

	var flatten_res: Dictionary = _flatten_squashfs_root(squashfs_root, clean_target, staging_name, is_cancelled_callback, progress_callback)
	_safe_remove_directory(staging_dir, clean_target)

	if not bool(flatten_res.get("success", false)):
		result["error"] = String(flatten_res.get("error", "Failed to flatten AppImage contents"))
		return result

	var apprun_path: String = clean_target.path_join("AppRun").simplify_path()
	if PathUtils.is_path_under_root(apprun_path, clean_target) and FileAccess.file_exists(apprun_path):
		var apprun_err: int = _set_unix_permissions(apprun_path, UNIX_PERMS_0755)
		if apprun_err == OK:
			OgsLogger.info("unix_permissions_applied", {
				"component": "library",
				"tool_id": tool_id,
				"version": version,
				"archive_format": "AppImage",
				"files_updated": 1
			})
		elif custom_permission_setter.is_valid() or OS.get_name() == "Linux":
			result["error"] = "Failed to set executable permissions on AppRun"
			return result

	result["success"] = true
	result["file_count"] = int(flatten_res.get("file_count", 0))
	return result

# Private helper: moves contents of squashfs-root/ directly into target_dir
func _flatten_squashfs_root(squashfs_root: String, target_dir: String, staging_dir_name: String, is_cancelled_callback: Callable, progress_callback: Callable) -> Dictionary:
	var root_dir: DirAccess = DirAccess.open(squashfs_root)
	if root_dir == null:
		return {"success": false, "error": "Failed to open AppImage squashfs-root directory", "file_count": 0}

	var top_entries: Array[String] = []
	root_dir.list_dir_begin()
	var item_name: String = root_dir.get_next()
	while not item_name.is_empty():
		if item_name != "." and item_name != "..":
			top_entries.append(item_name)
		item_name = root_dir.get_next()
	root_dir.list_dir_end()

	if top_entries.is_empty():
		return {"success": false, "error": "AppImage squashfs-root directory is empty", "file_count": 0}

	var total_files: int = _count_files_without_following_links(squashfs_root)
	var moved_top_count: int = 0
	var total_top: int = top_entries.size()

	for entry_name: String in top_entries:
		if _is_cancelled(is_cancelled_callback):
			return {"success": false, "error": "cancelled", "file_count": 0}

		if entry_name == staging_dir_name:
			return {"success": false, "error": "AppImage entry collides with staging directory", "file_count": 0}

		var src_item: String = squashfs_root.path_join(entry_name).simplify_path()
		var dst_item: String = target_dir.path_join(entry_name).simplify_path()
		if not PathUtils.is_path_under_root(src_item, squashfs_root) or src_item == squashfs_root:
			return {"success": false, "error": "AppImage source path escapes squashfs-root", "file_count": 0}
		if not PathUtils.is_path_under_root(dst_item, target_dir) or dst_item == target_dir:
			return {"success": false, "error": "AppImage destination path escapes target directory", "file_count": 0}

		if not _move_item_within_bounds(src_item, dst_item, squashfs_root, target_dir):
			return {"success": false, "error": "Failed to move extracted AppImage item into target directory", "file_count": 0}

		moved_top_count += 1
		if progress_callback.is_valid():
			var reported_done: int = total_files if moved_top_count == total_top and total_files > 0 else moved_top_count
			var reported_total: int = total_files if moved_top_count == total_top and total_files > 0 else maxi(total_top, 1)
			progress_callback.call(reported_done, reported_total)

	return {"success": true, "error": "", "file_count": maxi(total_files, moved_top_count)}

# Private helper: moves a file, symlink, or directory cleanly inside validated roots
func _move_item_within_bounds(src_item: String, dst_item: String, src_root: String, dst_root: String) -> bool:
	if not PathUtils.is_path_under_root(src_item, src_root) or not PathUtils.is_path_under_root(dst_item, dst_root):
		return false
	if src_item == src_root or dst_item == dst_root:
		return false

	var dst_parent: String = dst_item.get_base_dir()
	var dst_name: String = dst_item.get_file()
	var dst_parent_dir: DirAccess = DirAccess.open(dst_parent)
	var dst_is_link: bool = dst_parent_dir != null and dst_parent_dir.is_link(dst_name)
	var dst_exists_dir: bool = not dst_is_link and DirAccess.dir_exists_absolute(dst_item)
	var dst_exists_file: bool = FileAccess.file_exists(dst_item) or dst_is_link

	if not dst_exists_dir and not dst_exists_file:
		return DirAccess.rename_absolute(src_item, dst_item) == OK

	var src_parent_dir: DirAccess = DirAccess.open(src_item.get_base_dir())
	var src_is_link: bool = src_parent_dir != null and src_parent_dir.is_link(src_item.get_file())
	var src_is_dir: bool = not src_is_link and DirAccess.dir_exists_absolute(src_item)

	if src_is_dir and dst_exists_dir:
		var s_dir: DirAccess = DirAccess.open(src_item)
		if s_dir == null:
			return false
		s_dir.list_dir_begin()
		var child_name: String = s_dir.get_next()
		while not child_name.is_empty():
			if child_name != "." and child_name != "..":
				var child_src: String = src_item.path_join(child_name).simplify_path()
				var child_dst: String = dst_item.path_join(child_name).simplify_path()
				if not _move_item_within_bounds(child_src, child_dst, src_root, dst_root):
					s_dir.list_dir_end()
					return false
			child_name = s_dir.get_next()
		s_dir.list_dir_end()
		DirAccess.remove_absolute(src_item)
		return true

	# Overwrite existing file or symlink cleanly
	if dst_exists_dir:
		if not _safe_remove_directory(dst_item, dst_root):
			return false
	else:
		if DirAccess.remove_absolute(dst_item) != OK:
			return false
	return DirAccess.rename_absolute(src_item, dst_item) == OK

# Private helper: grants 0755 executable permissions to standalone Linux binaries in target_dir and target_dir/bin
func _apply_linux_zip_permissions(target_dir: String, tool_id: String, version: String) -> void:
	var scan_dirs: Array[String] = [target_dir]
	var bin_dir: String = target_dir.path_join("bin").simplify_path()
	var root_access: DirAccess = DirAccess.open(target_dir)
	var bin_is_link: bool = root_access != null and root_access.is_link("bin")
	if not bin_is_link and DirAccess.dir_exists_absolute(bin_dir) and PathUtils.is_path_under_root(bin_dir, target_dir):
		scan_dirs.append(bin_dir)

	var updated_count: int = 0
	for dir_path: String in scan_dirs:
		var dir: DirAccess = DirAccess.open(dir_path)
		if dir == null:
			continue
		dir.list_dir_begin()
		var entry_name: String = dir.get_next()
		while not entry_name.is_empty():
			if entry_name != "." and entry_name != "..":
				if not dir.current_is_dir() and not dir.is_link(entry_name):
					var file_path: String = dir_path.path_join(entry_name).simplify_path()
					if PathUtils.is_path_under_root(file_path, target_dir) and is_linux_executable_candidate(file_path):
						var perm_err: int = _set_unix_permissions(file_path, UNIX_PERMS_0755)
						if perm_err == OK:
							updated_count += 1
						else:
							OgsLogger.warn("unix_permission_update_failed", {
								"component": "library",
								"tool_id": tool_id,
								"version": version,
								"archive_format": "zip",
								"local_path": file_path,
								"error_code": perm_err
							})
			entry_name = dir.get_next()
		dir.list_dir_end()

	OgsLogger.info("unix_permissions_applied", {
		"component": "library",
		"tool_id": tool_id,
		"version": version,
		"archive_format": "zip",
		"files_updated": updated_count
	})

# Private helper: executes a command through the mockable runner seam or OS.execute_with_pipe
func _run_command(executable: String, args: PackedStringArray, on_progress: Callable, is_cancelled_callback: Callable = Callable(), working_dir: String = "") -> Dictionary:
	if custom_command_runner.is_valid():
		return custom_command_runner.call(executable, args, on_progress)
	return _execute_command(executable, args, on_progress, is_cancelled_callback, working_dir)

# Private helper: spawns a non-blocking child process with cooperative cancellation support
func _execute_command(executable: String, args: PackedStringArray, on_progress: Callable, is_cancelled_callback: Callable, working_dir: String = "") -> Dictionary:
	var result_dict: Dictionary = {
		"exit_code": -1,
		"stdout": "",
		"stderr": "",
		"cancelled": false
	}

	var spawn_exe: String = executable
	var spawn_args: PackedStringArray = args
	if not working_dir.is_empty():
		spawn_exe = "/bin/sh"
		spawn_args = PackedStringArray([
			"-c",
			"cd \"$1\" && shift && exec \"$@\"",
			"_",
			working_dir,
			executable
		])
		spawn_args.append_array(args)

	var pipe_res: Dictionary = OS.execute_with_pipe(spawn_exe, spawn_args, false)
	if pipe_res.is_empty() or not pipe_res.has("pid"):
		result_dict["stderr"] = "Failed to spawn process: %s" % spawn_exe
		return result_dict

	var pid: int = int(pipe_res["pid"])
	if _is_cancelled(is_cancelled_callback):
		if OS.is_process_running(pid):
			OS.kill(pid)
		result_dict["cancelled"] = true
		return result_dict

	var stdio: FileAccess = pipe_res.get("stdio")
	var stderr: FileAccess = pipe_res.get("stderr")
	var stdout_acc: String = ""
	var stderr_acc: String = ""

	while true:
		if _is_cancelled(is_cancelled_callback):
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

# Private helper: applies Unix permissions via custom seam or FileAccess.set_unix_permissions
func _set_unix_permissions(file_path: String, permissions: int) -> int:
	if custom_permission_setter.is_valid():
		return int(custom_permission_setter.call(file_path, permissions))
	return int(FileAccess.set_unix_permissions(file_path, permissions as FileAccess.UnixPermissionFlags))

# Private helper: resolves host OS name via mockable seam or OS.get_name()
func _get_host_os_name() -> String:
	if os_name_provider.is_valid():
		return String(os_name_provider.call())
	return OS.get_name()

# Private helper: evaluates optional cancellation callback safely
static func _is_cancelled(is_cancelled_callback: Callable) -> bool:
	return is_cancelled_callback.is_valid() and bool(is_cancelled_callback.call())

# Private helper: copies large files in 1 MB chunks with cooperative cancellation checks
static func _copy_file_chunked(src_path: String, dst_path: String, is_cancelled_callback: Callable = Callable()) -> String:
	var src: FileAccess = FileAccess.open(src_path, FileAccess.READ)
	if src == null:
		return "Failed to open source archive for staging"
	var dst: FileAccess = FileAccess.open(dst_path, FileAccess.WRITE)
	if dst == null:
		src.close()
		return "Failed to create staged AppImage file"

	while not src.eof_reached():
		if _is_cancelled(is_cancelled_callback):
			src.close()
			dst.close()
			return "cancelled"
		var chunk: PackedByteArray = src.get_buffer(1024 * 1024)
		if chunk.size() == 0:
			break
		dst.store_buffer(chunk)
		if dst.get_error() != OK:
			src.close()
			dst.close()
			return "Failed while writing staged AppImage file"

	src.close()
	dst.close()
	return "ok"

# Private helper: sanitizes staged AppImage filename to prevent path injection
static func _sanitize_appimage_filename(raw_name: String) -> String:
	var clean: String = raw_name.strip_edges().replace("/", "_").replace("\\", "_").replace(":", "_")
	if clean.is_empty() or clean == "." or clean == ".." or clean.contains(".."):
		return "tool.AppImage"
	if not clean.to_lower().ends_with(".appimage"):
		return clean + ".AppImage"
	return clean

# Private helper: counts non-directory files without following directory symlinks
static func _count_files_without_following_links(dir_path: String) -> int:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return 0
	var count: int = 0
	dir.list_dir_begin()
	var entry_name: String = dir.get_next()
	while not entry_name.is_empty():
		if entry_name != "." and entry_name != "..":
			var item_path: String = dir_path.path_join(entry_name)
			if dir.is_link(entry_name):
				count += 1
			elif dir.current_is_dir():
				count += _count_files_without_following_links(item_path)
			else:
				count += 1
		entry_name = dir.get_next()
	dir.list_dir_end()
	return count

# Private helper: checks whether a directory contains zero entries
static func _is_dir_empty(dir_path: String) -> bool:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return false
	dir.list_dir_begin()
	var entry_name: String = dir.get_next()
	while not entry_name.is_empty():
		if entry_name != "." and entry_name != "..":
			dir.list_dir_end()
			return false
		entry_name = dir.get_next()
	dir.list_dir_end()
	return true

# Private helper: recursively deletes a directory only if strictly inside allowed_root
static func _safe_remove_directory(dir_path: String, allowed_root: String) -> bool:
	var clean_target: String = dir_path.simplify_path()
	var clean_root: String = allowed_root.simplify_path()
	if clean_target.is_empty() or clean_root.is_empty():
		return false
	if clean_target == clean_root:
		return false
	if not PathUtils.is_path_under_root(clean_target, clean_root):
		return false
	if not DirAccess.dir_exists_absolute(clean_target):
		return true
	return _remove_dir_recursive_no_symlink_follow(clean_target) == OK

# Private helper: deletes directory tree without traversing into symlinks
static func _remove_dir_recursive_no_symlink_follow(dir_path: String) -> int:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return DirAccess.get_open_error()
	dir.list_dir_begin()
	var entry_name: String = dir.get_next()
	while not entry_name.is_empty():
		if entry_name != "." and entry_name != "..":
			var item_path: String = dir_path.path_join(entry_name)
			if dir.is_link(entry_name) or not dir.current_is_dir():
				var rm_err: int = DirAccess.remove_absolute(item_path)
				if rm_err != OK:
					dir.list_dir_end()
					return rm_err
			else:
				var sub_err: int = _remove_dir_recursive_no_symlink_follow(item_path)
				if sub_err != OK:
					dir.list_dir_end()
					return sub_err
		entry_name = dir.get_next()
	dir.list_dir_end()
	return DirAccess.remove_absolute(dir_path)

## Computes a common root directory prefix from a list of archive paths.
## Returns a common root prefix ending with '/' if all entries share it.
static func _compute_common_root_prefix(paths: Array[String]) -> String:
	if paths.is_empty():
		return ""
	var candidate: String = ""
	var saw_root_file: bool = false
	for path: String in paths:
		var clean: String = String(path)
		if clean.is_empty():
			continue
		if clean.ends_with("/"):
			var trimmed_dir: String = clean.trim_suffix("/")
			if trimmed_dir.is_empty():
				continue
			var dir_slash: int = trimmed_dir.find("/")
			var dir_first: String = (trimmed_dir + "/") if dir_slash == -1 else trimmed_dir.substr(0, dir_slash + 1)
			if candidate == "":
				candidate = dir_first
			elif candidate != dir_first:
				return ""
			continue
		if clean.find("/") == -1:
			saw_root_file = true
			break
		var first: String = clean.substr(0, clean.find("/") + 1)
		if candidate == "":
			candidate = first
		elif candidate != first:
			return ""
	if saw_root_file:
		return ""
	return candidate

## Checks that a zip path is safe and relative (no traversal, no absolute paths).
static func _is_safe_zip_path(path: String) -> bool:
	if path.is_empty():
		return false
	if path.begins_with("/") or path.begins_with("\\"):
		return false
	if path.find(":") != -1:
		return false
	var parts: PackedStringArray = path.split("/")
	for part: String in parts:
		if part == "..":
			return false
	return true

# Private helper: validates tar symlink target stays inside target_dir
static func _is_tar_symlink_target_safe(link_dir: String, link_target: String, target_dir: String) -> bool:
	if link_target.strip_edges().is_empty():
		return false
	if link_target.find(":") != -1 or link_target.begins_with("\\"):
		return false
	var clean_target: String = link_target.replace("\\", "/")
	if clean_target.begins_with("/"):
		return PathUtils.is_path_under_root(clean_target.simplify_path(), target_dir)
	var resolved: String = link_dir.path_join(clean_target).simplify_path()
	return PathUtils.is_path_under_root(resolved, target_dir)

# Private helper: validates tar hardlink target stays inside target_dir
static func _is_tar_hardlink_target_safe(link_target: String, root_prefix: String, strip_components: int, target_dir: String) -> bool:
	if link_target.strip_edges().is_empty():
		return false
	if link_target.begins_with("/") or link_target.begins_with("\\") or link_target.find(":") != -1:
		return false
	var slash_target: String = link_target.replace("\\", "/")
	for part: String in slash_target.split("/"):
		if part == "..":
			return false
	while slash_target.begins_with("./"):
		slash_target = slash_target.substr(2)
	if slash_target.is_empty() or slash_target == ".":
		return false
	if strip_components > 0 and not root_prefix.is_empty():
		if not slash_target.begins_with(root_prefix):
			return false
		slash_target = slash_target.substr(root_prefix.length())
		if slash_target.is_empty():
			return false
	var resolved: String = target_dir.path_join(slash_target).simplify_path()
	return PathUtils.is_path_under_root(resolved, target_dir)

# Private helper: checks tool_id / version identifiers for path separators or traversal
static func _has_unsafe_identifier_chars(value: String) -> bool:
	return value.contains("/") or value.contains("\\") or value.contains("..") or value.contains(":")

# Private helper: delete archive after successful extraction
func _cleanup_archive(archive_path: String) -> Error:
	if FileAccess.file_exists(archive_path):
		return DirAccess.remove_absolute(archive_path)
	return OK
