## ProjectSealToolCopier: Copies required tools into local project ogs_tools folder.
##
## Implements recursive directory copy operations used during the
## "Seal for Delivery" workflow.

extends RefCounted
class_name ProjectSealToolCopier

const OgsLogger = preload("res://scripts/logging/logger.gd")
const PathUtils = preload("res://scripts/utils/path_utils.gd")
const _COPY_CHUNK_SIZE: int = 1_048_576 # 1 MB

## POSIX 0755 permission mask (rwxr-xr-x) for executable Linux tool binaries.
const UNIX_PERMS_0755: int = (
	FileAccess.UNIX_READ_OWNER |
	FileAccess.UNIX_WRITE_OWNER |
	FileAccess.UNIX_EXECUTE_OWNER |
	FileAccess.UNIX_READ_GROUP |
	FileAccess.UNIX_EXECUTE_GROUP |
	FileAccess.UNIX_READ_OTHER |
	FileAccess.UNIX_EXECUTE_OTHER
)

## Optional host-OS override for testing: func() -> String (defaults to OS.get_name()).
var os_name_provider: Callable = Callable()

## Optional permission getter for testing: func(path: String) -> int.
var custom_permission_getter: Callable = Callable()

## Optional permission setter for testing: func(path: String, permissions: int) -> int.
var custom_permission_setter: Callable = Callable()

## Optional symlink detector for testing: func(path: String) -> bool.
var custom_link_checker: Callable = Callable()

## Optional symlink target reader for testing: func(path: String) -> String.
var custom_link_reader: Callable = Callable()

## Optional symlink creator for testing: func(source: String, target: String) -> int.
var custom_link_creator: Callable = Callable()

var _last_error: String = ""

## Copies installed tools from the Central Library to the project's ogs_tools folder.
## Only copies tools from manifest that are not already populated in <project_dir>/ogs_tools/<id>_<version>.
##
## @param manifest: StackManifest containing tool definitions
## @param project_dir: Absolute path to the project root directory
## @param library: Optional LibraryManager instance (created if null)
## @return: Dictionary with keys: success (bool), errors (Array), tools_copied (Array)
static func copy_tools_to_project(
	manifest: StackManifest,
	project_dir: String,
	library: LibraryManager = null
) -> Dictionary:
	var result: Dictionary = {
		"success": false,
		"errors": [],
		"tools_copied": []
	}

	if manifest == null:
		result.errors.append("Manifest is null.")
		return result
	if project_dir.is_empty():
		result.errors.append("Project directory is empty.")
		return result

	var tools_dir: String = project_dir.path_join("ogs_tools")
	if not PathUtils.is_path_under_root(tools_dir, project_dir):
		result.errors.append("ogs_tools directory escapes project root.")
		return result

	if not DirAccess.dir_exists_absolute(tools_dir):
		var err: Error = DirAccess.make_dir_recursive_absolute(tools_dir)
		if err != OK and not DirAccess.dir_exists_absolute(tools_dir):
			result.errors.append("Failed to create ./ogs_tools directory: %s" % error_string(err))
			return result

	var lib: LibraryManager = library if library != null else LibraryManager.new()
	var copier := ProjectSealToolCopier.new()

	for tool in manifest.tools:
		if not (tool is Dictionary):
			continue
		var tool_dict: Dictionary = tool as Dictionary
		var tool_id: String = String(tool_dict.get("id", "")).strip_edges()
		var version: String = String(tool_dict.get("version", "")).strip_edges()
		if tool_id.is_empty() or version.is_empty():
			continue

		var dest_folder_name: String = "%s_%s" % [tool_id, version]
		var dest_path: String = tools_dir.path_join(dest_folder_name)
		if not PathUtils.is_path_under_root(dest_path, tools_dir, copier._get_host_os_name()):
			result.errors.append("Destination path escapes ogs_tools root for tool: %s v%s" % [tool_id, version])
			return result

		# Check if already populated
		if DirAccess.dir_exists_absolute(dest_path):
			var existing_count: int = copier._count_files_recursive(dest_path)
			if existing_count > 0:
				OgsLogger.debug("tool_already_populated_in_ogs_tools", {
					"component": "sealer",
					"tool_id": tool_id,
					"version": version
				})
				continue

		if not lib.tool_exists(tool_id, version):
			OgsLogger.debug("tool_not_in_library_for_copy", {
				"component": "sealer",
				"tool_id": tool_id,
				"version": version
			})
			continue

		var source_path: String = lib.get_tool_path(tool_id, version)
		if source_path.is_empty() or not DirAccess.dir_exists_absolute(source_path):
			result.errors.append("Cannot resolve source path for tool: %s v%s" % [tool_id, version])
			continue

		var dest_existed_before: bool = DirAccess.dir_exists_absolute(dest_path)
		copier._last_error = ""
		var copy_stats: Dictionary = {"permissions_preserved": 0, "symlinks_created": 0}
		var copy_err: int = copier._copy_directory_recursive(
			source_path,
			dest_path,
			Callable(),
			{},
			Callable(),
			source_path,
			dest_path,
			copy_stats
		)
		if copy_err != OK:
			if not dest_existed_before and DirAccess.dir_exists_absolute(dest_path) and PathUtils.is_path_under_root(dest_path, tools_dir, copier._get_host_os_name()):
				_remove_dir_recursive_no_symlink_follow(dest_path)
			var err_detail: String = copier._last_error if not copier._last_error.is_empty() else error_string(copy_err)
			result.errors.append("Failed to copy %s v%s: %s" % [tool_id, version, err_detail])
			if not copier._last_error.is_empty():
				return result
			continue

		if int(copy_stats["permissions_preserved"]) > 0 or int(copy_stats["symlinks_created"]) > 0:
			OgsLogger.info("seal_tool_unix_metadata_preserved", {
				"component": "sealer",
				"tool_id": tool_id,
				"version": version,
				"permissions_preserved": int(copy_stats["permissions_preserved"]),
				"symlinks_created": int(copy_stats["symlinks_created"])
			})

		result.tools_copied.append("%s v%s" % [tool_id, version])
		OgsLogger.info("tool_copied_to_ogs_tools", {
			"component": "sealer",
			"tool_id": tool_id,
			"version": version
		})

	result.success = result.errors.is_empty()
	return result

## Copies all manifest tools from central library to project ./ogs_tools.
## Parameters:
## project_path (String): Absolute project path
## manifest (StackManifest): Parsed and validated stack manifest
## library (LibraryManager): Library manager instance for tool path resolution
## progress_callback (Callable): Optional callback for progress reporting (phase, current, total)
## cancel_check (Callable): Optional callback returning bool to check for cooperative cancellation
## Returns:
## Dictionary: {"success": bool, "cancelled": bool, "errors": Array, "tools_copied": Array}
func copy_tools_to_local(
	project_path: String,
	manifest: StackManifest,
	library: LibraryManager,
	progress_callback: Callable = Callable(),
	cancel_check: Callable = Callable()
) -> Dictionary:
	## Copies all required tools from library into the project-local ogs_tools folder.
	var result: Dictionary = {
		"success": false,
		"cancelled": false,
		"errors": [],
		"tools_copied": []
	}

	if _is_cancelled(cancel_check):
		result.cancelled = true
		result.errors.append("Seal cancelled by user.")
		return result

	if manifest == null:
		result.errors.append("Manifest is null.")
		return result
	if project_path.is_empty():
		result.errors.append("Project directory is empty.")
		return result
	if library == null:
		result.errors.append("Library manager is null.")
		return result

	var host_os: String = _get_host_os_name()
	var tools_dir: String = project_path.path_join("ogs_tools")
	if not PathUtils.is_path_under_root(tools_dir, project_path, host_os):
		result.errors.append("ogs_tools directory escapes project root.")
		return result

	if not DirAccess.dir_exists_absolute(tools_dir):
		var dir: DirAccess = DirAccess.open(project_path)
		if dir == null:
			result.errors.append("Cannot open project directory for writing: %s" % project_path)
			return result

		var make_err: Error = dir.make_dir("ogs_tools")
		if make_err != OK:
			result.errors.append("Failed to create ./ogs_tools directory: %s" % error_string(make_err))
			return result

	# Pre-count total files across all tools before copying starts
	var total_files: int = 0
	for tool in manifest.tools:
		if _is_cancelled(cancel_check):
			result.cancelled = true
			result.errors.append("Seal cancelled by user.")
			return result
		var tool_id: String = String(tool.get("id", ""))
		var version: String = String(tool.get("version", ""))
		var source_path: String = library.get_tool_path(tool_id, version)
		if not source_path.is_empty() and DirAccess.dir_exists_absolute(source_path):
			total_files += _count_files_recursive(source_path)

	if total_files == 0:
		_notify_progress(progress_callback, "Step 1/2: Copying tools", 0, 0)
	else:
		_notify_progress(progress_callback, "Step 1/2: Copying tools", 0, total_files)

	var progress_context: Dictionary = {
		"current": 0,
		"total": total_files
	}

	for tool in manifest.tools:
		if _is_cancelled(cancel_check):
			result.cancelled = true
			result.errors.append("Seal cancelled by user.")
			return result

		var tool_id: String = String(tool.get("id", ""))
		var version: String = String(tool.get("version", ""))
		var source_path: String = library.get_tool_path(tool_id, version)
		if source_path.is_empty():
			result.errors.append("Cannot resolve tool path: %s v%s" % [tool_id, version])
			continue

		var dest_path: String = tools_dir.path_join("%s_%s" % [tool_id, version])
		if not PathUtils.is_path_under_root(dest_path, tools_dir, host_os):
			result.errors.append("Destination path escapes ogs_tools root: %s v%s" % [tool_id, version])
			return result

		var dest_existed_before: bool = DirAccess.dir_exists_absolute(dest_path)
		_last_error = ""
		var copy_stats: Dictionary = {"permissions_preserved": 0, "symlinks_created": 0}
		var copy_err: int = _copy_directory_recursive(
			source_path,
			dest_path,
			progress_callback,
			progress_context,
			cancel_check,
			source_path,
			dest_path,
			copy_stats
		)
		if copy_err != OK:
			if _is_cancelled(cancel_check) or copy_err == ERR_SKIP:
				result.cancelled = true
				result.errors.append("Seal cancelled by user.")
				return result
			if not dest_existed_before and DirAccess.dir_exists_absolute(dest_path) and PathUtils.is_path_under_root(dest_path, tools_dir, host_os):
				_remove_dir_recursive_no_symlink_follow(dest_path)
			var err_detail: String = _last_error if not _last_error.is_empty() else error_string(copy_err)
			result.errors.append("Failed to copy %s v%s: %s" % [tool_id, version, err_detail])
			if not _last_error.is_empty():
				return result
			continue

		if int(copy_stats["permissions_preserved"]) > 0 or int(copy_stats["symlinks_created"]) > 0:
			OgsLogger.info("seal_tool_unix_metadata_preserved", {
				"component": "sealer",
				"tool_id": tool_id,
				"version": version,
				"permissions_preserved": int(copy_stats["permissions_preserved"]),
				"symlinks_created": int(copy_stats["symlinks_created"])
			})

		result.tools_copied.append("%s v%s" % [tool_id, version])
		OgsLogger.debug("tool_copied_to_sealed", {
			"component": "sealer",
			"tool_id": tool_id,
			"version": version
		})

	if not result.errors.is_empty():
		return result

	result.success = true
	return result

## Recursively counts total files within a directory.
## Parameters:
## dir_path (String): Directory to count files in
## Returns:
## int: Total number of files
func count_files_recursive(dir_path: String) -> int:
	## Public helper to count files in a directory.
	return _count_files_recursive(dir_path)

## Recursively counts total files and symlinks within a directory hierarchy without following symlinks.
func _count_files_recursive(dir_path: String) -> int:
	## Recursively traverses directory to count non-directory files and symlinks.
	var count: int = 0
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return 0

	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if file_name != "." and file_name != "..":
			var item_path: String = dir_path.path_join(file_name)
			if _is_entry_link(dir, dir_path, file_name):
				count += 1
			elif dir.current_is_dir():
				count += _count_files_recursive(item_path)
			else:
				count += 1
		file_name = dir.get_next()

	dir.list_dir_end()
	return count

## Recursively copies one directory to another, preserving Unix permissions and safe relative symlinks.
## Parameters:
## source (String): Source directory path
## dest (String): Destination directory path
## progress_callback (Callable): Optional progress callback
## progress_context (Dictionary): Shared mutable tracking dictionary with "current" and "total"
## cancel_check (Callable): Optional cancellation callback returning bool
## source_root (String): Root directory of the source tool (defaults to source)
## dest_root (String): Root directory of the copied tool (defaults to dest)
## stats (Dictionary): Optional mutable stats counter dictionary
## Returns:
## int: Godot error code (OK on success, ERR_SKIP on cancellation)
func _copy_directory_recursive(
	source: String,
	dest: String,
	progress_callback: Callable = Callable(),
	progress_context: Dictionary = {},
	cancel_check: Callable = Callable(),
	source_root: String = "",
	dest_root: String = "",
	stats: Dictionary = {}
) -> int:
	## Copies nested directory content preserving structure, Unix permissions, and contained symlinks.
	if _is_cancelled(cancel_check):
		return ERR_SKIP

	var effective_source_root: String = source if source_root.is_empty() else source_root
	var effective_dest_root: String = dest if dest_root.is_empty() else dest_root

	if not DirAccess.dir_exists_absolute(dest):
		var mk_err: Error = DirAccess.make_dir_recursive_absolute(dest)
		if mk_err != OK and not DirAccess.dir_exists_absolute(dest):
			return mk_err

	var dir: DirAccess = DirAccess.open(source)
	if dir == null:
		return FAILED

	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if _is_cancelled(cancel_check):
			dir.list_dir_end()
			return ERR_SKIP

		if file_name == "." or file_name == "..":
			file_name = dir.get_next()
			continue

		var source_item: String = source.path_join(file_name)
		var dest_item: String = dest.path_join(file_name)
		if _is_entry_link(dir, source, file_name):
			var link_err: int = _copy_symlink(
				dir,
				source,
				file_name,
				source_item,
				dest,
				dest_item,
				effective_source_root,
				effective_dest_root
			)
			if link_err != OK:
				dir.list_dir_end()
				return link_err
			if not stats.is_empty():
				stats["symlinks_created"] = int(stats.get("symlinks_created", 0)) + 1
			if not progress_context.is_empty():
				progress_context["current"] = int(progress_context.get("current", 0)) + 1
				_notify_progress(
					progress_callback,
					"Step 1/2: Copying tools",
					int(progress_context["current"]),
					int(progress_context["total"])
				)
		elif dir.current_is_dir():
			var recurse_err: int = _copy_directory_recursive(
				source_item,
				dest_item,
				progress_callback,
				progress_context,
				cancel_check,
				effective_source_root,
				effective_dest_root,
				stats
			)
			if recurse_err != OK:
				dir.list_dir_end()
				return recurse_err
		else:
			var file_err: int = _copy_file(source_item, dest_item, cancel_check, stats)
			if file_err != OK:
				dir.list_dir_end()
				return file_err
			if not progress_context.is_empty():
				progress_context["current"] = int(progress_context.get("current", 0)) + 1
				_notify_progress(
					progress_callback,
					"Step 1/2: Copying tools",
					int(progress_context["current"]),
					int(progress_context["total"])
				)

		file_name = dir.get_next()

	dir.list_dir_end()
	return OK

## Validates a source symlink target and recreates it as a safe relative symlink at destination.
func _copy_symlink(
	dir: DirAccess,
	source_dir: String,
	entry_name: String,
	source_item: String,
	dest_dir: String,
	dest_item: String,
	source_root: String,
	dest_root: String
) -> int:
	var raw_target: String = _read_link_target(dir, source_dir, entry_name)
	var validation: Dictionary = _resolve_and_validate_symlink(
		source_dir,
		dest_dir,
		source_root,
		dest_root,
		raw_target
	)
	if not bool(validation.get("valid", false)):
		var reason: String = String(validation.get("error", "Unsafe symlink target escapes tool root"))
		_last_error = reason
		OgsLogger.error("seal_symlink_rejected", {
			"component": "sealer",
			"reason": reason,
			"relative_entry": _relative_subpath(source_root, source_item),
			"local_path": source_item
		})
		return ERR_INVALID_DATA

	var rel_target: String = String(validation["relative_target"])
	var dest_access: DirAccess = DirAccess.open(dest_dir)
	if dest_access != null:
		if dest_access.is_link(entry_name) or FileAccess.file_exists(dest_item):
			DirAccess.remove_absolute(dest_item)

	var create_err: int = _create_link(dest_access, rel_target, dest_item)
	if create_err != OK:
		_last_error = "Failed to recreate symlink (%s)" % error_string(create_err)
		OgsLogger.error("seal_symlink_create_failed", {
			"component": "sealer",
			"relative_entry": _relative_subpath(source_root, source_item),
			"error_code": create_err
		})
		return create_err

	return OK

## Validates that a symlink target resolves strictly inside source_root and dest_root
## and returns a normalized relative link target safe for DirAccess.create_link().
func _resolve_and_validate_symlink(
	source_dir: String,
	dest_dir: String,
	source_root: String,
	dest_root: String,
	raw_target: String
) -> Dictionary:
	if raw_target.strip_edges().is_empty():
		return {"valid": false, "relative_target": "", "error": "Symlink target is empty"}

	if raw_target.find(":") != -1 or raw_target.begins_with("\\"):
		return {"valid": false, "relative_target": "", "error": "Symlink target uses disallowed path prefix"}

	var clean_target: String = raw_target.replace("\\", "/")
	var host_os: String = _get_host_os_name()
	var norm_src_root: String = source_root.simplify_path().replace("\\", "/").trim_suffix("/")
	var norm_src_dir: String = source_dir.simplify_path().replace("\\", "/").trim_suffix("/")
	var norm_dst_root: String = dest_root.simplify_path().replace("\\", "/").trim_suffix("/")
	var norm_dst_dir: String = dest_dir.simplify_path().replace("\\", "/").trim_suffix("/")

	if norm_src_root.is_empty() or norm_dst_root.is_empty():
		return {"valid": false, "relative_target": "", "error": "Tool root cannot be empty"}

	var rel_from_root: String = ""
	if clean_target.begins_with("/"):
		var resolved_abs: String = clean_target.simplify_path().replace("\\", "/")
		var effective_src_root: String = norm_src_root
		if not PathUtils.is_path_under_root(resolved_abs, effective_src_root, host_os):
			if norm_src_root.begins_with("user://") or norm_src_root.begins_with("res://"):
				var global_src_root: String = ProjectSettings.globalize_path(norm_src_root).simplify_path().replace("\\", "/").trim_suffix("/")
				if PathUtils.is_path_under_root(resolved_abs, global_src_root, host_os):
					effective_src_root = global_src_root
				else:
					return {"valid": false, "relative_target": "", "error": "Absolute symlink target escapes source tool root"}
			else:
				return {"valid": false, "relative_target": "", "error": "Absolute symlink target escapes source tool root"}
		rel_from_root = _relative_subpath(effective_src_root, resolved_abs)
	else:
		if not PathUtils.is_path_under_root(norm_src_dir, norm_src_root, host_os):
			return {"valid": false, "relative_target": "", "error": "Symlink parent directory escapes source tool root"}
		var dir_rel: String = _relative_subpath(norm_src_root, norm_src_dir)
		var stack: Array[String] = []
		if not dir_rel.is_empty():
			for part: String in dir_rel.split("/"):
				if not part.is_empty() and part != ".":
					stack.append(part)
		for seg: String in clean_target.split("/"):
			if seg.is_empty() or seg == ".":
				continue
			if seg == "..":
				if stack.is_empty():
					return {"valid": false, "relative_target": "", "error": "Relative symlink target escapes tool root"}
				stack.pop_back()
			else:
				stack.append(seg)
		rel_from_root = "/".join(stack)

		var direct_src_resolved: String = norm_src_dir.path_join(clean_target).simplify_path().replace("\\", "/")
		if not PathUtils.is_path_under_root(direct_src_resolved, norm_src_root, host_os):
			return {"valid": false, "relative_target": "", "error": "Relative symlink target escapes source tool root"}

	var resolved_dst_target: String = norm_dst_root if rel_from_root.is_empty() else norm_dst_root.path_join(rel_from_root).simplify_path().replace("\\", "/")
	if not PathUtils.is_path_under_root(resolved_dst_target, norm_dst_root, host_os):
		return {"valid": false, "relative_target": "", "error": "Symlink target escapes destination tool root"}

	var safe_relative: String = _compute_relative_link_target(norm_dst_dir, resolved_dst_target)
	var final_dst_check: String = norm_dst_dir.path_join(safe_relative).simplify_path().replace("\\", "/")
	if not PathUtils.is_path_under_root(final_dst_check, norm_dst_root, host_os):
		return {"valid": false, "relative_target": "", "error": "Normalized symlink target escapes destination tool root"}

	return {
		"valid": true,
		"relative_target": safe_relative,
		"error": ""
	}

## Computes the relative path from a directory to a target path under the same root.
static func _compute_relative_link_target(from_dir: String, to_target: String) -> String:
	var norm_from: String = from_dir.simplify_path().replace("\\", "/").trim_suffix("/")
	var norm_to: String = to_target.simplify_path().replace("\\", "/").trim_suffix("/")
	if norm_from == norm_to:
		return "."

	var from_parts: Array[String] = _split_non_empty_parts(norm_from)
	var to_parts: Array[String] = _split_non_empty_parts(norm_to)

	var common_len: int = 0
	var max_common: int = mini(from_parts.size(), to_parts.size())
	while common_len < max_common and from_parts[common_len] == to_parts[common_len]:
		common_len += 1

	var rel_parts: Array[String] = []
	for _i in range(common_len, from_parts.size()):
		rel_parts.append("..")
	for i in range(common_len, to_parts.size()):
		rel_parts.append(to_parts[i])

	if rel_parts.is_empty():
		return "."
	return "/".join(rel_parts)

## Splits a normalized slash path into non-empty path components.
static func _split_non_empty_parts(path: String) -> Array[String]:
	var parts: Array[String] = []
	for seg: String in path.split("/"):
		if not seg.is_empty():
			parts.append(seg)
	return parts

## Returns the subpath of target relative to root, or "" if equal.
static func _relative_subpath(root_dir: String, target_path: String) -> String:
	var norm_root: String = root_dir.simplify_path().replace("\\", "/").trim_suffix("/")
	var norm_target: String = target_path.simplify_path().replace("\\", "/").trim_suffix("/")
	if norm_target == norm_root:
		return ""
	var prefix: String = norm_root + "/"
	if norm_target.begins_with(prefix):
		return norm_target.substr(prefix.length())
	return norm_target

## Checks whether a directory entry is a symbolic link using mockable seam or DirAccess.is_link().
func _is_entry_link(dir: DirAccess, parent_dir: String, entry_name: String) -> bool:
	if custom_link_checker.is_valid():
		return bool(custom_link_checker.call(parent_dir.path_join(entry_name)))
	return dir != null and dir.is_link(entry_name)

## Reads the target of a symbolic link using mockable seam or DirAccess.read_link().
func _read_link_target(dir: DirAccess, parent_dir: String, entry_name: String) -> String:
	if custom_link_reader.is_valid():
		return String(custom_link_reader.call(parent_dir.path_join(entry_name)))
	if dir != null:
		return dir.read_link(entry_name)
	return ""

## Creates a symbolic link using mockable seam or DirAccess.create_link().
func _create_link(dest_dir: DirAccess, relative_target: String, dest_item_path: String) -> int:
	if custom_link_creator.is_valid():
		return int(custom_link_creator.call(relative_target, dest_item_path))
	if dest_dir != null:
		return int(dest_dir.create_link(relative_target, dest_item_path))
	var parent_dir: DirAccess = DirAccess.open(dest_item_path.get_base_dir())
	if parent_dir == null:
		return FAILED
	return int(parent_dir.create_link(relative_target, dest_item_path))

## Reads Unix permission bits via mockable seam or FileAccess.get_unix_permissions().
func _get_unix_permissions(file_path: String) -> int:
	if custom_permission_getter.is_valid():
		return int(custom_permission_getter.call(file_path))
	return int(FileAccess.get_unix_permissions(file_path))

## Applies Unix permission bits via mockable seam or FileAccess.set_unix_permissions().
func _set_unix_permissions(file_path: String, permissions: int) -> int:
	if custom_permission_setter.is_valid():
		return int(custom_permission_setter.call(file_path, permissions))
	return int(FileAccess.set_unix_permissions(file_path, permissions as FileAccess.UnixPermissionFlags))

## Resolves host OS name via mockable seam or OS.get_name().
func _get_host_os_name() -> String:
	if os_name_provider.is_valid():
		return String(os_name_provider.call())
	return OS.get_name()

## Recursively removes a partial destination directory without following symlinks.
static func _remove_dir_recursive_no_symlink_follow(dir_path: String) -> void:
	if dir_path.is_empty():
		return
	var parent_path: String = dir_path.get_base_dir()
	var entry_name: String = dir_path.get_file()
	if not parent_path.is_empty() and not entry_name.is_empty():
		var parent_dir: DirAccess = DirAccess.open(parent_path)
		if parent_dir != null and parent_dir.is_link(entry_name):
			DirAccess.remove_absolute(dir_path)
			return
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var child_name: String = dir.get_next()
	while not child_name.is_empty():
		if child_name != "." and child_name != "..":
			var child_path: String = dir_path.path_join(child_name)
			if dir.is_link(child_name) or not dir.current_is_dir():
				DirAccess.remove_absolute(child_path)
			else:
				_remove_dir_recursive_no_symlink_follow(child_path)
		child_name = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)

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

## Copies a single file from source to destination using chunked reads.
## Uses 1MB chunks to avoid loading entire large binaries into memory.
## Preserves Unix file permissions on Linux after closing the written file handle.
## Parameters:
## source (String): Source file path
## dest (String): Destination file path
## cancel_check (Callable): Optional cancellation callback returning bool
## stats (Dictionary): Optional mutable stats counter dictionary
## Returns:
## int: Godot error code (OK on success, ERR_SKIP on cancellation)
func _copy_file(source: String, dest: String, cancel_check: Callable = Callable(), stats: Dictionary = {}) -> int:
	## Copies one file in 1MB chunks to keep memory usage bounded and preserves Linux permissions.
	if _is_cancelled(cancel_check):
		return ERR_SKIP

	var file: FileAccess = FileAccess.open(source, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()

	var out_file: FileAccess = FileAccess.open(dest, FileAccess.WRITE)
	if out_file == null:
		file.close()
		return FileAccess.get_open_error()

	while not file.eof_reached():
		if _is_cancelled(cancel_check):
			file.close()
			out_file.close()
			return ERR_SKIP
		var chunk: PackedByteArray = file.get_buffer(_COPY_CHUNK_SIZE)
		if chunk.size() == 0:
			break
		out_file.store_buffer(chunk)
		var write_err: Error = out_file.get_error()
		if write_err != OK:
			file.close()
			out_file.close()
			return write_err

	var final_write_err: Error = out_file.get_error()
	file.close()
	out_file.close()
	if final_write_err != OK:
		return final_write_err

	if _get_host_os_name() == "Linux":
		var source_perms: int = _get_unix_permissions(source)
		if custom_permission_getter.is_valid() and source_perms < 0:
			_last_error = "Failed to read Unix permissions"
			OgsLogger.error("seal_unix_permission_read_failed", {
				"component": "sealer",
				"local_path": source
			})
			return FAILED
		if source_perms > 0:
			var perm_err: int = _set_unix_permissions(dest, source_perms)
			if perm_err != OK:
				if custom_permission_setter.is_valid() or OS.get_name() == "Linux":
					_last_error = "Failed to apply Unix permissions (%s)" % error_string(perm_err)
					OgsLogger.error("seal_unix_permission_failed", {
						"component": "sealer",
						"local_path": dest,
						"error_code": perm_err
					})
					return perm_err
				OgsLogger.warn("seal_unix_permission_skipped_on_host", {
					"component": "sealer",
					"error_code": perm_err
				})
			elif not stats.is_empty():
				stats["permissions_preserved"] = int(stats.get("permissions_preserved", 0)) + 1

	return OK
