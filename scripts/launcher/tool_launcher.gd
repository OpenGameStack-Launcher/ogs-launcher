## ToolLauncher: Responsible for launching tools from the frozen stack.
##
## Applies tool-specific arguments, offline injection overrides, and returns
## structured error details for UI-friendly reporting.

extends RefCounted
class_name ToolLauncher

const PathUtils = preload("res://scripts/utils/path_utils.gd")

const OgsLogger = preload("res://scripts/logging/logger.gd")
const CryptoUtils = preload("res://scripts/utils/crypto_utils.gd")

## Handles spawning external tools from the frozen stack with correct environment and working directory.
##
## This class is responsible for:
## - Resolving tool paths relative to the project directory
## - Rejecting absolute or project-escaping tool paths
## - Enforcing optional sha256 verification when provided
## - Building tool-specific launch arguments (e.g., Godot's --path flag)
## - Spawning processes in a way that respects air-gap constraints
## - Returning detailed error information for troubleshooting

## Error codes for launch failures
enum LaunchError {
	SUCCESS = 0,
	TOOL_PATH_MISSING = 1,   ## Tool path field provided but empty
	TOOL_NOT_FOUND = 2,      ## Executable file not found at resolved path
	INVALID_PROJECT_DIR = 3, ## Project directory is empty or invalid
	SPAWN_FAILED = 4,        ## OS.create_process() returned error
	OFFLINE_CONFIG_FAILED = 5, ## Offline tool configuration injection failed
	TOOL_PATH_ABSOLUTE = 6,     ## Tool path is absolute and disallowed
	TOOL_PATH_OUTSIDE_ROOT = 7, ## Tool path resolves outside the project root
	TOOL_HASH_INVALID = 8,      ## Tool sha256 value is invalid or unreadable
	TOOL_HASH_MISMATCH = 9,     ## Tool sha256 does not match file contents
	GODOT_PROJECT_INIT_FAILED = 10, ## Godot project.godot discovery/creation failed
	INVALID_TOOL_ENTRY = 11,     ## Missing required tool ID or version
	UNSUPPORTED_PLATFORM = 12    ## Current OS is not supported for executable discovery
}

## File extensions that are never standalone executables on Linux/BSD platforms.
const _NON_EXEC_EXTENSIONS: Array = [".so", ".py", ".txt", ".sh", ".json", ".xml",
	".cfg", ".ini", ".md", ".png", ".svg", ".jpg", ".desktop", ".mo", ".po",
	".a", ".la", ".pc"]

## Supported Linux terminal emulators checked in preference order for interactive Git launch.
const LINUX_TERMINAL_EMULATORS: Array[String] = [
	"x-terminal-emulator",
	"gnome-terminal",
	"kgx",
	"konsole",
	"xfce4-terminal",
	"xterm"
]

## Fallback system directories searched when resolving Linux terminal emulators.
const _LINUX_FALLBACK_BIN_DIRS: Array[String] = ["/usr/bin", "/usr/local/bin", "/bin"]

## Platforms that enforce POSIX Unix execute permission bits.
const _UNIX_PLATFORMS: Array[String] = ["Linux", "macOS", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]

## POSIX 0755 permission mask (rwxr-xr-x) fallback when restoring execute bits.
const UNIX_PERMS_0755: int = (
	FileAccess.UNIX_READ_OWNER |
	FileAccess.UNIX_WRITE_OWNER |
	FileAccess.UNIX_EXECUTE_OWNER |
	FileAccess.UNIX_READ_GROUP |
	FileAccess.UNIX_EXECUTE_GROUP |
	FileAccess.UNIX_READ_OTHER |
	FileAccess.UNIX_EXECUTE_OTHER
)


## Launches a tool from the manifest with the project directory as working context.
##
## @param tool_entry: Dictionary with keys: id, version, (optional) path
## @param project_dir: Absolute path to the project root (where ogs_stack.json lives)
## @param target_file: Optional file path to pass to the launched tool
## @param launch_options: Optional test seams (os_name, terminal_lookup, path_env, process_spawner, permission_getter, permission_setter)
## @return: Dictionary with keys: success (bool), error_code (int), error_message (String), pid (int, -1 if failed)
static func launch(
	tool_entry: Dictionary,
	project_dir: String,
	target_file: String = "",
	launch_options: Dictionary = {}
) -> Dictionary:
	# Validate inputs
	if project_dir.is_empty():
		OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "empty_project_dir"})
		return _error_result(LaunchError.INVALID_PROJECT_DIR, "Project directory path is empty.")

	var os_name_override: String = String(launch_options.get("os_name", ""))
	var host_os: String = _get_host_os_name(os_name_override)
	var raw_terminal_lookup: Variant = launch_options.get("terminal_lookup", Callable())
	var terminal_lookup: Callable = raw_terminal_lookup if raw_terminal_lookup is Callable else Callable()
	var path_env_override: Variant = launch_options.get("path_env", null)
	var raw_process_spawner: Variant = launch_options.get("process_spawner", Callable())
	var process_spawner: Callable = raw_process_spawner if raw_process_spawner is Callable else Callable()
	var raw_perm_getter: Variant = launch_options.get("permission_getter", Callable())
	var permission_getter: Callable = raw_perm_getter if raw_perm_getter is Callable else Callable()
	var raw_perm_setter: Variant = launch_options.get("permission_setter", Callable())
	var permission_setter: Callable = raw_perm_setter if raw_perm_setter is Callable else Callable()
	
	var tool_id: String = String(tool_entry.get("id", "unknown"))
	var tool_version: String = String(tool_entry.get("version", "unknown"))
	var full_tool_path: String = ""
	
	if tool_id == "unknown" or tool_version == "unknown":
		OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "invalid_entry"})
		return _error_result(LaunchError.INVALID_TOOL_ENTRY, "Invalid tool entry in ogs_stack.json")
		
	# Check if path is provided (legacy support for project-relative paths)
	if tool_entry.has("path"):
		var tool_path: String = String(tool_entry["path"])
		if tool_path.is_empty():
			OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "empty_path"})
			return _error_result(LaunchError.TOOL_PATH_MISSING, "Tool path is empty.")
		
		# Resolve tool path (relative paths only, within project root)
		if tool_path.is_absolute_path():
			OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "absolute_path"})
			return _error_result(LaunchError.TOOL_PATH_ABSOLUTE, "Tool path must be project-relative.")
		full_tool_path = project_dir.path_join(tool_path)
		if not PathUtils.is_path_under_root(full_tool_path, project_dir, host_os):
			OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "path_escape"})
			return _error_result(LaunchError.TOOL_PATH_OUTSIDE_ROOT, "Tool path escapes project root.")
	else:
		# Path not provided in tool_entry.
		# Check if force_offline is enabled or if tool exists in local ogs_tools/
		var is_force_offline: bool = false
		var config_path: String = project_dir.path_join("ogs_config.json")
		if FileAccess.file_exists(config_path):
			var config_file: FileAccess = FileAccess.open(config_path, FileAccess.READ)
			if config_file != null:
				var config_text: String = config_file.get_as_text()
				config_file.close()
				var config_json: Variant = JSON.parse_string(config_text)
				if config_json is Dictionary:
					is_force_offline = bool((config_json as Dictionary).get("force_offline", false))
		if not is_force_offline and OfflineEnforcer.is_offline() and OfflineEnforcer.get_reason() == "force_offline":
			is_force_offline = true

		var local_res: Dictionary = resolve_local_ogs_tool(project_dir, tool_id, tool_version, host_os)
		if bool(local_res.get("available", false)):
			full_tool_path = String(local_res.get("full_path", ""))
		elif is_force_offline:
			OgsLogger.warn("tool_launch_failed", {
				"component": "launcher",
				"reason": "missing_local_tool_force_offline",
				"tool": tool_id,
				"version": tool_version
			})
			return _error_result(
				LaunchError.TOOL_NOT_FOUND,
				"Tool %s v%s not found in local ogs_tools/ and fallback to Central Library is blocked by force_offline policy." % [tool_id, tool_version]
			)
		else:
			# Not force_offline and not present in local ogs_tools/ - resolve from Central Library
			var resolver_result: Dictionary = _resolve_tool_from_library(LibraryManager.new(), tool_id, tool_version, host_os)
			if not bool(resolver_result["success"]):
				OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "not_installed", "tool": tool_id})
				return _error_result(resolver_result["error_code"] as LaunchError, String(resolver_result["error_message"]))
			full_tool_path = String(resolver_result["executable_path"])
		
	if not _tool_path_exists(full_tool_path):
		OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "not_found", "absolute_path": full_tool_path})
		return _error_result(LaunchError.TOOL_NOT_FOUND, "Tool executable not found at: %s" % full_tool_path)

	var hash_check: Dictionary = _validate_tool_hash(tool_entry, full_tool_path)
	if not bool(hash_check["success"]):
		OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "hash_check", "tool": tool_id})
		return _error_result(hash_check["error_code"] as LaunchError, String(hash_check["error_message"]))

	var launch_project_dir: String = project_dir
	if tool_id == "godot":
		var godot_project_result: Dictionary = _resolve_godot_project_dir(project_dir)
		if not bool(godot_project_result["success"]):
			OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "godot_project_init", "tool": tool_id})
			return _error_result(godot_project_result["error_code"] as LaunchError, String(godot_project_result["error_message"]))
		launch_project_dir = String(godot_project_result["launch_project_dir"])
	elif tool_id == "vscodium":
		_configure_vscodium_git(project_dir, host_os)
	
	# Build tool-specific arguments
	var args: PackedStringArray = _build_launch_arguments(tool_id, launch_project_dir, target_file, host_os)
	if OfflineEnforcer.is_offline():
		var inject: Dictionary = ToolConfigInjector.apply(tool_id, project_dir, launch_project_dir)
		if not bool(inject["success"]):
			OgsLogger.warn("tool_launch_failed", {"component": "launcher", "reason": "offline_inject", "tool": tool_id})
			return _error_result(LaunchError.OFFLINE_CONFIG_FAILED, String(inject["error_message"]))
		args.append_array(inject["args"] as PackedStringArray)
	else:
		ToolConfigInjector.clear(tool_id, launch_project_dir)
	
	# Resolve the final executable path and ensure Unix execute permissions
	var launch_path: String = _resolve_launch_path(full_tool_path, tool_id, host_os)
	if launch_path.is_empty():
		return _error_result(LaunchError.TOOL_NOT_FOUND, "macOS app bundle binary not found for tool: %s" % tool_id)
	ensure_unix_execute_permission(launch_path, host_os, permission_getter, permission_setter)

	var spawn_command: Dictionary = _resolve_spawn_command(
		tool_id,
		launch_path,
		launch_project_dir,
		args,
		host_os,
		terminal_lookup,
		path_env_override
	)
	if not bool(spawn_command.get("success", false)):
		return _error_result(
			spawn_command.get("error_code", LaunchError.TOOL_NOT_FOUND) as LaunchError,
			String(spawn_command.get("error_message", "Failed to build tool launch command."))
		)

	var spawn_executable: String = String(spawn_command.get("executable", launch_path))
	var spawn_args: PackedStringArray = spawn_command.get("args", args) as PackedStringArray
	var pid: int = int(process_spawner.call(spawn_executable, spawn_args)) if process_spawner.is_valid() else OS.create_process(spawn_executable, spawn_args)
	if pid == -1:
		OgsLogger.error("tool_launch_failed", {"component": "launcher", "reason": "spawn_failed", "tool": tool_id})
		return _error_result(LaunchError.SPAWN_FAILED, "Failed to spawn process for tool: %s" % tool_id)
	OgsLogger.info("tool_launched", {"component": "launcher", "tool": tool_id, "project": project_dir.get_file()})
	
	return {
		"success": true,
		"error_code": LaunchError.SUCCESS,
		"error_message": "",
		"pid": pid
	}

## Resolves a launchable Godot project directory.
##
## Looks for an existing project.godot within the OGS project folder.
## If missing, creates a minimal project.godot under the OGS game/ folder
## using ogs_stack.json stack_name as the project name when available.
static func _resolve_godot_project_dir(project_dir: String) -> Dictionary:
	var existing_project_dir = _find_existing_godot_project_dir(project_dir)
	if not existing_project_dir.is_empty():
		return {
			"success": true,
			"launch_project_dir": existing_project_dir,
			"created": false
		}

	var project_name = _resolve_ogs_project_name(project_dir)
	var godot_project_dir = project_dir.path_join("game")
	var create_result = _create_godot_project_file(godot_project_dir, project_name)
	if not create_result["success"]:
		return {
			"success": false,
			"error_code": LaunchError.GODOT_PROJECT_INIT_FAILED,
			"error_message": create_result["error_message"]
		}

	OgsLogger.info("godot_project_created", {
		"component": "launcher",
		"project": project_dir.get_file(),
		"project_name": project_name
	})
	return {
		"success": true,
		"launch_project_dir": godot_project_dir,
		"created": true
	}


## Builds tool-specific launch arguments.
##
## Different tools require different arguments to operate in the project context:
## - Godot: --editor --path <project_dir> (opens the project in editor mode)
## - Git (Windows): --cd=<project_dir> (opens Git Bash at project root)
## - VSCodium: [--no-sandbox on Linux] <project_dir> [target_file]
## - Blender, GIMP, Krita: (pass the target file directly if provided)
static func _build_launch_arguments(
	tool_id: String,
	project_dir: String,
	target_file: String = "",
	os_name_override: String = ""
) -> PackedStringArray:
	var args: PackedStringArray = PackedStringArray()
	var host_os: String = _get_host_os_name(os_name_override)
	
	match tool_id:
		"godot":
			# Force editor mode so launch never depends on a configured main scene.
			args.append("--editor")
			args.append("--path")
			args.append(project_dir)
		"git":
			if host_os == "Windows":
				args.append("--cd=%s" % project_dir)
		"vscodium":
			# Ubuntu 26.04 AppArmor blocks Electron's user-namespace sandbox for portable builds.
			if host_os == "Linux":
				args.append("--no-sandbox")
			args.append(project_dir)
			if not target_file.is_empty():
				args.append(target_file)
		_:
			if not target_file.is_empty():
				args.append(target_file)
	
	return args

## Finds an existing Godot project.godot path and returns its parent directory.
static func _find_existing_godot_project_dir(project_dir: String) -> String:
	# Prefer canonical OGS layout first, then legacy locations.
	var common_paths = ["game/project.godot", "project_source/project.godot", "project.godot"]
	for relative_path in common_paths:
		var candidate = project_dir.path_join(relative_path)
		if FileAccess.file_exists(candidate):
			return candidate.get_base_dir()

	var recursive_match = _find_first_project_godot(project_dir, 3, 0)
	if recursive_match.is_empty():
		return ""
	return recursive_match.get_base_dir()

## Recursively searches for project.godot up to the provided depth.
static func _find_first_project_godot(directory: String, max_depth: int, depth: int) -> String:
	if depth > max_depth:
		return ""

	var project_file = directory.path_join("project.godot")
	if FileAccess.file_exists(project_file):
		return project_file

	var dir = DirAccess.open(directory)
	if dir == null:
		return ""

	dir.list_dir_begin()
	var entry = dir.get_next()
	while entry != "":
		if dir.current_is_dir() and not entry.begins_with(".") and entry != "ogs_tools":
			var nested_result = _find_first_project_godot(directory.path_join(entry), max_depth, depth + 1)
			if not nested_result.is_empty():
				dir.list_dir_end()
				return nested_result
		entry = dir.get_next()
	dir.list_dir_end()

	return ""

## Resolves the display project name from ogs_stack.json or falls back to folder name.
static func _resolve_ogs_project_name(project_dir: String) -> String:
	var stack_path = project_dir.path_join("ogs_stack.json")
	if FileAccess.file_exists(stack_path):
		var stack_file = FileAccess.open(stack_path, FileAccess.READ)
		if stack_file != null:
			var parse = JSON.parse_string(stack_file.get_as_text())
			stack_file.close()
			if parse is Dictionary:
				var stack_name = String(parse.get("stack_name", "")).strip_edges()
				if not stack_name.is_empty():
					return stack_name

	var fallback_name = project_dir.get_file().strip_edges()
	if fallback_name.is_empty():
		return "OGS Project"
	return fallback_name

## Creates a minimal Godot 4.x project.godot at the given Godot project directory.
static func _create_godot_project_file(godot_project_dir: String, project_name: String) -> Dictionary:
	var mkdir_result = DirAccess.make_dir_recursive_absolute(godot_project_dir)
	if mkdir_result != OK and not DirAccess.dir_exists_absolute(godot_project_dir):
		return {
			"success": false,
			"error_message": "Failed to create Godot project directory: %s" % godot_project_dir
		}

	var config_path = godot_project_dir.path_join("project.godot")
	var file = FileAccess.open(config_path, FileAccess.WRITE)
	if file == null:
		return {
			"success": false,
			"error_message": "Failed to create Godot project file at: %s" % config_path
		}

	var safe_name = project_name.replace("\\", "\\\\").replace("\"", "\\\"")
	var content = "config_version=5\n\n[application]\nconfig/name=\"%s\"\n" % safe_name
	file.store_string(content)
	file.close()
	return {"success": true}


## Helper to construct error result dictionaries.
static func _error_result(error_code: LaunchError, message: String) -> Dictionary:
	return {
		"success": false,
		"error_code": error_code,
		"error_message": message,
		"pid": -1
	}

## Resolves a tool executable from the project-local ogs_tools directory.
##
## Validates path containment within the project root to guard against traversal attacks.
## Inspects <project_dir>/ogs_tools/<tool_id>_<version> using ogs_metadata.json (executable_path)
## when present, or falls back to convention-based executable search.
##
## @param project_dir: Absolute path to the project root directory
## @param tool_id: Tool identifier (e.g. "godot", "blender")
## @param tool_version: Tool version string (e.g. "4.7.2", "4.2")
## @return: Dictionary with keys: available (bool), full_path (String), error (String)
static func resolve_local_ogs_tool(
	project_dir: String,
	tool_id: String,
	tool_version: String,
	os_name_override: String = ""
) -> Dictionary:
	if project_dir.is_empty():
		return {
			"available": false,
			"full_path": "",
			"error": "Project directory is empty."
		}
	if tool_id.is_empty() or tool_id == "unknown":
		return {
			"available": false,
			"full_path": "",
			"error": "Tool ID is empty or invalid."
		}

	var host_os: String = _get_host_os_name(os_name_override)
	var tools_dir: String = project_dir.path_join("ogs_tools")
	if not PathUtils.is_path_under_root(tools_dir, project_dir, host_os):
		return {
			"available": false,
			"full_path": "",
			"error": "Local ogs_tools directory escapes project root."
		}
	if not DirAccess.dir_exists_absolute(tools_dir):
		return {
			"available": false,
			"full_path": "",
			"error": "Local ogs_tools directory does not exist."
		}

	# Identify local tool directory: check <tool_id>_<tool_version> first, then <tool_id>
	var clean_version: String = "" if (tool_version == "?" or tool_version == "unknown") else tool_version
	var candidate_dirs: Array[String] = []
	if not clean_version.is_empty():
		candidate_dirs.append(tools_dir.path_join("%s_%s" % [tool_id, clean_version]))
	candidate_dirs.append(tools_dir.path_join(tool_id))

	var local_tool_dir: String = ""
	for c_dir in candidate_dirs:
		if PathUtils.is_path_under_root(c_dir, project_dir, host_os) and DirAccess.dir_exists_absolute(c_dir):
			local_tool_dir = c_dir
			break

	if local_tool_dir.is_empty():
		return {
			"available": false,
			"full_path": "",
			"error": "Local tool directory not found for %s in ogs_tools/" % tool_id
		}

	# 1. Check ogs_metadata.json
	var metadata_path: String = local_tool_dir.path_join("ogs_metadata.json")
	if FileAccess.file_exists(metadata_path):
		var file: FileAccess = FileAccess.open(metadata_path, FileAccess.READ)
		if file != null:
			var text: String = file.get_as_text()
			file.close()
			var json: JSON = JSON.new()
			if json.parse(text) == OK and json.data is Dictionary:
				var metadata: Dictionary = json.data as Dictionary
				if metadata.has("executable_path"):
					var rel_exe: String = String(metadata["executable_path"])
					if not rel_exe.is_empty() and not rel_exe.is_absolute_path():
						var exe_path: String = local_tool_dir.path_join(rel_exe)
						if PathUtils.is_path_under_root(exe_path, local_tool_dir, host_os) and _tool_path_exists(exe_path):
							return {
								"available": true,
								"full_path": exe_path,
								"error": ""
							}

	# 2. Fallback heuristic executable discovery
	var fallback_exe: String = _find_executable_in_directory(local_tool_dir, tool_id, host_os)
	if not fallback_exe.is_empty() and _tool_path_exists(fallback_exe):
		return {
			"available": true,
			"full_path": fallback_exe,
			"error": ""
		}

	return {
		"available": false,
		"full_path": "",
		"error": "No executable found in local tool directory: %s" % local_tool_dir.get_file()
	}

## Resolves tool executable path from the library.
## Parameters:
##   library (LibraryManager): Library manager instance
##   tool_id (String): Tool identifier (e.g., "godot", "blender")
##   tool_version (String): Tool version (e.g., "4.7.2", "4.2")
##   os_name_override (String): Optional host OS override for cross-platform tests
## Returns:
##   Dictionary: {success: bool, error_code: int, error_message: String, executable_path: String}
static func _resolve_tool_from_library(
	library: LibraryManager,
	tool_id: String,
	tool_version: String,
	os_name_override: String = ""
) -> Dictionary:
	if not library.tool_exists(tool_id, tool_version):
		return {
			"success": false,
			"error_code": LaunchError.TOOL_NOT_FOUND,
			"error_message": "Tool %s v%s not found in library" % [tool_id, tool_version],
			"executable_path": ""
		}
	
	var tool_dir: String = library.get_tool_path(tool_id, tool_version)
	if tool_dir.is_empty():
		return {
			"success": false,
			"error_code": LaunchError.TOOL_NOT_FOUND,
			"error_message": "Failed to resolve library path for %s v%s" % [tool_id, tool_version],
			"executable_path": ""
		}
	
	var host_os: String = _get_host_os_name(os_name_override)
	# Try to find the exact executable path from the installed tool's portable metadata
	var metadata_path: String = tool_dir.path_join("ogs_metadata.json")
	if FileAccess.file_exists(metadata_path):
		var file: FileAccess = FileAccess.open(metadata_path, FileAccess.READ)
		if file:
			var text: String = file.get_as_text()
			file.close()
			var json: JSON = JSON.new()
			if json.parse(text) == OK:
				var metadata: Variant = json.data
				if typeof(metadata) == TYPE_DICTIONARY and (metadata as Dictionary).has("executable_path"):
					var rel_exe: String = String((metadata as Dictionary)["executable_path"])
					if not rel_exe.is_empty() and not rel_exe.is_absolute_path():
						var exe_path: String = tool_dir.path_join(rel_exe)
						if PathUtils.is_path_under_root(exe_path, tool_dir, host_os) and _tool_path_exists(exe_path):
							return {
								"success": true,
								"error_code": LaunchError.SUCCESS,
								"error_message": "",
								"executable_path": exe_path
							}
	
	# Fallback: Find executable within tool directory using legacy heuristics
	var executable_path: String = _find_executable_in_directory(tool_dir, tool_id, host_os)
	if executable_path.is_empty():
		return {
			"success": false,
			"error_code": LaunchError.TOOL_NOT_FOUND,
			"error_message": "No executable found in tool directory: %s" % tool_dir,
			"executable_path": ""
		}
	
	return {
		"success": true,
		"error_code": LaunchError.SUCCESS,
		"error_message": "",
		"executable_path": executable_path
	}

## Returns the resolved host OS name, honoring an explicit test override when provided.
static func _get_host_os_name(os_name_override: String = "") -> String:
	return OS.get_name() if os_name_override.is_empty() else os_name_override

## Returns true when the target platform is Linux or BSD.
static func _is_linux_or_bsd(os_name_override: String = "") -> bool:
	return _get_host_os_name(os_name_override) in ["Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]

## Returns true when the target platform uses POSIX Unix permission bits.
static func _is_unix_platform(os_name_override: String = "") -> bool:
	return _get_host_os_name(os_name_override) in _UNIX_PLATFORMS

## Returns the executable file extension for the current platform.
static func _get_executable_extension(os_name_override: String = "") -> String:
	var os_name: String = _get_host_os_name(os_name_override)
	match os_name:
		"Windows":
			return ".exe"
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			return ""
		"macOS":
			return ".app"
		_:
			return ""

## Returns true if the current platform is supported for executable discovery.
static func _is_platform_supported(os_name_override: String = "") -> bool:
	return _get_host_os_name(os_name_override) in ["Windows", "Linux", "macOS", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]

## Returns true if a tool path exists as a file or, on macOS, as a .app directory bundle.
static func _tool_path_exists(tool_path: String) -> bool:
	if FileAccess.file_exists(tool_path):
		return true
	# On macOS, .app bundles are directories; also accept them as valid tool paths.
	if tool_path.to_lower().ends_with(".app") and DirAccess.dir_exists_absolute(tool_path):
		return true
	return false

## Resolves the launchable executable path for a tool path.
## On macOS, .app bundles are directories; this returns the binary inside the bundle.
## On all other platforms, returns the path unchanged.
## Returns an empty string when the bundle binary cannot be located on macOS.
static func _resolve_launch_path(tool_path: String, tool_id: String, os_name_override: String = "") -> String:
	if _get_host_os_name(os_name_override) == "macOS" and tool_path.to_lower().ends_with(".app"):
		# macOS .app bundle: the binary lives at <Name>.app/Contents/MacOS/<Name>
		var bundle_name = tool_path.get_file().get_basename()
		var binary = tool_path.path_join("Contents/MacOS").path_join(bundle_name)
		if FileAccess.file_exists(binary):
			return binary
		# Fallback: try the tool_id as the binary name
		var fallback = tool_path.path_join("Contents/MacOS").path_join(tool_id)
		if FileAccess.file_exists(fallback):
			return fallback
		# Binary not found inside bundle; return empty to signal launch failure.
		OgsLogger.warn("tool_launch_failed", {
			"component": "launcher",
			"reason": "app_bundle_binary_not_found",
			"tool_id": tool_id
		})
		return ""
	return tool_path

## Checks whether a filename looks like an executable on the current platform.
static func _is_executable_filename(file_name: String, os_name_override: String = "") -> bool:
	var ext: String = _get_executable_extension(os_name_override)
	if ext.is_empty():
		# On Linux/BSD, executables may or may not have dots (e.g. Godot_v4.7.2-stable_linux.x86_64).
		# Reject files with known non-executable extensions (.so, .py, .txt, .sh, .json, etc.).
		var lower = file_name.to_lower()
		for nex in _NON_EXEC_EXTENSIONS:
			if lower.ends_with(nex):
				return false
		return not file_name.get_basename().is_empty()
	else:
		return file_name.to_lower().ends_with(ext)

## Finds the main executable within a tool directory.
## Uses tool-specific conventions to locate the executable.
## Parameters:
##   directory (String): Absolute path to tool directory
##   tool_id (String): Tool identifier for convention-based search
##   os_name_override (String): Optional host OS override for cross-platform tests
## Returns:
##   String: Absolute path to executable, or empty string if not found
static func _find_executable_in_directory(
	directory: String,
	tool_id: String,
	os_name_override: String = ""
) -> String:
	var host_os: String = _get_host_os_name(os_name_override)
	if not _is_platform_supported(host_os):
		OgsLogger.error("unsupported_platform", {
			"component": "launcher",
			"os": host_os,
			"tool_id": tool_id
		})
		return ""

	var dir: DirAccess = DirAccess.open(directory)
	if dir == null:
		return ""

	var ext: String = _get_executable_extension(host_os)
	var is_unix_linux: bool = _is_linux_or_bsd(host_os)

	# Tool-specific executable naming conventions
	match tool_id:
		"godot":
			# Look for Godot_*<ext> or godot<ext>, prioritizing non-console binaries
			dir.list_dir_begin()
			var godot_file: String = dir.get_next()
			var godot_console_fallback: String = ""
			while godot_file != "":
				if godot_file.to_lower().begins_with("godot") and _is_executable_filename(godot_file, host_os):
					var exe_path: String = directory.path_join(godot_file)
					if _tool_path_exists(exe_path):
						var lower: String = godot_file.to_lower()
						if not _is_console_binary_name(lower):
							dir.list_dir_end()
							return exe_path
						elif godot_console_fallback.is_empty():
							godot_console_fallback = exe_path
				godot_file = dir.get_next()
			dir.list_dir_end()
			if not godot_console_fallback.is_empty():
				OgsLogger.warn("tool_launcher_fallback_executable_used", {
					"component": "launcher",
					"directory": directory,
					"executable": godot_console_fallback.get_file(),
					"reason": "console_wrapper_fallback",
					"tool_id": tool_id
				})
				return godot_console_fallback
		"blender":
			var blender_exe: String = directory.path_join("blender" + ext)
			if _tool_path_exists(blender_exe):
				return blender_exe
		"krita":
			if is_unix_linux:
				var krita_apprun: String = directory.path_join("AppRun")
				if _tool_path_exists(krita_apprun):
					return krita_apprun
			var krita_bin: String = directory.path_join("bin").path_join("krita" + ext)
			if _tool_path_exists(krita_bin):
				return krita_bin
			var krita_exe: String = directory.path_join("krita" + ext)
			if _tool_path_exists(krita_exe):
				return krita_exe
		"gimp":
			if is_unix_linux:
				var gimp_apprun: String = directory.path_join("AppRun")
				if _tool_path_exists(gimp_apprun):
					return gimp_apprun
			var gimp_bin: String = directory.path_join("bin").path_join("gimp" + ext)
			if _tool_path_exists(gimp_bin):
				return gimp_bin
			var gimp_exe: String = directory.path_join("gimp" + ext)
			if _tool_path_exists(gimp_exe):
				return gimp_exe
		"audacity":
			if is_unix_linux:
				var audacity_apprun: String = directory.path_join("AppRun")
				if _tool_path_exists(audacity_apprun):
					return audacity_apprun
			var audacity_bin: String = directory.path_join("bin").path_join("audacity" + ext)
			if _tool_path_exists(audacity_bin):
				return audacity_bin
			var audacity_exe: String = directory.path_join("audacity" + ext)
			if _tool_path_exists(audacity_exe):
				return audacity_exe
		"git":
			var git_bash: String = directory.path_join("git-bash" + ext)
			if _tool_path_exists(git_bash):
				return git_bash
			var git_bash_plain: String = directory.path_join("git-bash")
			if _tool_path_exists(git_bash_plain):
				return git_bash_plain
			var git_cmd: String = directory.path_join("cmd").path_join("git" + ext)
			if _tool_path_exists(git_cmd):
				return git_cmd
			var git_bin: String = directory.path_join("bin").path_join("git" + ext)
			if _tool_path_exists(git_bin):
				return git_bin
			var git_plain: String = directory.path_join("bin").path_join("git")
			if _tool_path_exists(git_plain):
				return git_plain
		"vscodium":
			var vscodium_exe: String = directory.path_join("VSCodium" + ext)
			if _tool_path_exists(vscodium_exe):
				return vscodium_exe
			var vscodium_plain: String = directory.path_join("VSCodium")
			if _tool_path_exists(vscodium_plain):
				return vscodium_plain
			var codium_plain: String = directory.path_join("codium")
			if _tool_path_exists(codium_plain):
				return codium_plain
			var codium_ext: String = directory.path_join("codium" + ext)
			if _tool_path_exists(codium_ext):
				return codium_ext
			var bin_codium_plain: String = directory.path_join("bin").path_join("codium")
			if _tool_path_exists(bin_codium_plain):
				return bin_codium_plain
			var bin_codium_ext: String = directory.path_join("bin").path_join("codium" + ext)
			if _tool_path_exists(bin_codium_ext):
				return bin_codium_ext

	# Unpacked AppImage entry point fallback for any tool on Linux/Unix.
	if is_unix_linux:
		var generic_apprun: String = directory.path_join("AppRun")
		if _tool_path_exists(generic_apprun):
			return generic_apprun

	# Fallback: scan for executable files or .app bundles in directory
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	var exe_files: Array[String] = []
	while file_name != "":
		var is_app_bundle: bool = file_name.to_lower().ends_with(".app") and dir.current_is_dir()
		if (not dir.current_is_dir() and _is_executable_filename(file_name, host_os)) or is_app_bundle:
			exe_files.append(file_name)
		file_name = dir.get_next()
	dir.list_dir_end()

	if exe_files.is_empty():
		return ""

	# 1. Exact match with tool_id (prefer non-console)
	var exact_candidates = []
	for exe in exe_files:
		if exe.get_basename().to_lower() == tool_id.to_lower():
			if not _is_console_binary_name(exe):
				return directory.path_join(exe)
			exact_candidates.append(exe)
	if not exact_candidates.is_empty():
		OgsLogger.warn("tool_launcher_fallback_executable_used", {
			"component": "launcher",
			"directory": directory,
			"executable": exact_candidates[0],
			"reason": "exact_match_console",
			"tool_id": tool_id
		})
		return directory.path_join(exact_candidates[0])

	# 2. Contains tool_id (prefer non-console)
	var contains_candidates = []
	for exe in exe_files:
		if exe.to_lower().contains(tool_id.to_lower()):
			if not _is_console_binary_name(exe):
				OgsLogger.warn("tool_launcher_fallback_executable_used", {
					"component": "launcher",
					"directory": directory,
					"executable": exe,
					"reason": "heuristic_contains_tool_id",
					"tool_id": tool_id
				})
				return directory.path_join(exe)
			contains_candidates.append(exe)

	if not contains_candidates.is_empty():
		OgsLogger.warn("tool_launcher_fallback_executable_used", {
			"component": "launcher",
			"directory": directory,
			"executable": contains_candidates[0],
			"reason": "heuristic_contains_tool_id_console",
			"tool_id": tool_id
		})
		return directory.path_join(contains_candidates[0])

	# 3. Filter out common uninstaller/setup names and console binaries, and pick the first
	var filtered_candidates = []
	for exe in exe_files:
		var lower_name = exe.to_lower()
		if not lower_name.begins_with("unins") and not lower_name.begins_with("setup"):
			if not _is_console_binary_name(lower_name):
				OgsLogger.warn("tool_launcher_fallback_executable_used", {
					"component": "launcher",
					"directory": directory,
					"executable": exe,
					"reason": "heuristic_first_non_installer",
					"tool_id": tool_id
				})
				return directory.path_join(exe)
			filtered_candidates.append(exe)

	if not filtered_candidates.is_empty():
		OgsLogger.warn("tool_launcher_fallback_executable_used", {
			"component": "launcher",
			"directory": directory,
			"executable": filtered_candidates[0],
			"reason": "heuristic_first_console",
			"tool_id": tool_id
		})
		return directory.path_join(filtered_candidates[0])

	# 4. Absolute fallback
	var chosen = exe_files[0]
	OgsLogger.warn("tool_launcher_fallback_executable_used", {
		"component": "launcher",
		"directory": directory,
		"executable": chosen,
		"reason": "arbitrary_first_executable",
		"tool_id": tool_id
	})
	return directory.path_join(chosen)

## Checks if an executable filename corresponds to a console wrapper.
static func _is_console_binary_name(name: String) -> bool:
	var lower = name.to_lower()
	return lower.ends_with("_console.exe") or lower.ends_with("_console") or lower.contains("console")


## Validates sha256 when present in the tool entry.
static func _validate_tool_hash(tool_entry: Dictionary, full_tool_path: String) -> Dictionary:
	if not tool_entry.has("sha256"):
		return {"success": true}
	var sha_value = String(tool_entry.get("sha256", "")).strip_edges().to_lower()
	if sha_value.is_empty() or not _is_hex_sha256(sha_value):
		return {
			"success": false,
			"error_code": LaunchError.TOOL_HASH_INVALID,
			"error_message": "Tool sha256 value is invalid."
		}
	var hash_result = CryptoUtils.compute_sha256(full_tool_path)
	if not hash_result["success"]:
		return {
			"success": false,
			"error_code": LaunchError.TOOL_HASH_INVALID,
			"error_message": hash_result["error_message"]
		}
	if hash_result["sha256"] != sha_value:
		return {
			"success": false,
			"error_code": LaunchError.TOOL_HASH_MISMATCH,
			"error_message": "Tool sha256 does not match file contents."
		}
	return {"success": true}

## Validates sha256 hex format (64 hex characters).
static func _is_hex_sha256(value: String) -> bool:
	if value.length() != 64:
		return false
	for character in value:
		var code = character.unicode_at(0)
		var is_digit = code >= 48 and code <= 57
		var is_lower = code >= 97 and code <= 102
		var is_upper = code >= 65 and code <= 70
		if not (is_digit or is_lower or is_upper):
			return false
	return true

## Ensures owner-execute permissions are set on Linux/Unix before spawning a tool binary.
## Preserves existing read/write permission bits when possible, falling back to 0755 (rwxr-xr-x).
static func ensure_unix_execute_permission(
	file_path: String,
	os_name_override: String = "",
	permission_getter: Callable = Callable(),
	permission_setter: Callable = Callable()
) -> Dictionary:
	if not _is_unix_platform(os_name_override):
		return {"success": true, "changed": false, "permissions": 0, "error_code": OK}
	if file_path.is_empty():
		return {"success": false, "changed": false, "permissions": 0, "error_code": ERR_INVALID_PARAMETER}

	var current_perms: int = (
		int(permission_getter.call(file_path))
		if permission_getter.is_valid()
		else int(FileAccess.get_unix_permissions(file_path))
	)
	if current_perms > 0 and (current_perms & FileAccess.UNIX_EXECUTE_OWNER) != 0:
		return {"success": true, "changed": false, "permissions": current_perms, "error_code": OK}

	var desired_perms: int = UNIX_PERMS_0755 if current_perms <= 0 else (current_perms | FileAccess.UNIX_EXECUTE_OWNER)
	var err: int = (
		int(permission_setter.call(file_path, desired_perms))
		if permission_setter.is_valid()
		else int(FileAccess.set_unix_permissions(file_path, desired_perms as FileAccess.UnixPermissionFlags))
	)
	if err == OK:
		OgsLogger.info("tool_execute_permission_repaired", {
			"component": "launcher",
			"executable": file_path.get_file(),
			"absolute_path": file_path,
			"permissions": desired_perms
		})
		return {"success": true, "changed": true, "permissions": desired_perms, "error_code": OK}

	OgsLogger.warn("tool_execute_permission_repair_failed", {
		"component": "launcher",
		"executable": file_path.get_file(),
		"absolute_path": file_path,
		"error_code": err
	})
	return {"success": false, "changed": false, "permissions": current_perms, "error_code": err}

## Detects an installed Linux terminal emulator in preference order.
## Returns the terminal binary path/name, or an empty string if none is installed.
static func find_linux_terminal(
	terminal_lookup: Callable = Callable(),
	path_env_override: Variant = null
) -> String:
	for term_name: String in LINUX_TERMINAL_EMULATORS:
		if terminal_lookup.is_valid():
			var lookup_result: Variant = terminal_lookup.call(term_name)
			if lookup_result is bool and bool(lookup_result):
				return term_name
			if lookup_result is String and not String(lookup_result).is_empty():
				return String(lookup_result)
			continue

		var search_dirs: Array[String] = []
		if path_env_override is Array:
			for item: Variant in (path_env_override as Array):
				var dir_str: String = String(item).strip_edges()
				if not dir_str.is_empty() and not search_dirs.has(dir_str):
					search_dirs.append(dir_str)
		else:
			var raw_path: String = String(path_env_override) if path_env_override != null else OS.get_environment("PATH")
			var use_semicolon: bool = raw_path.contains(";") or (OS.get_name() == "Windows" and raw_path.length() >= 2 and raw_path[1] == ":")
			var separator: String = ";" if use_semicolon else ":"
			for segment: String in raw_path.split(separator, false):
				var trimmed: String = segment.strip_edges()
				if not trimmed.is_empty() and not search_dirs.has(trimmed):
					search_dirs.append(trimmed)
		if path_env_override == null:
			for fallback_dir: String in _LINUX_FALLBACK_BIN_DIRS:
				if not search_dirs.has(fallback_dir):
					search_dirs.append(fallback_dir)

		for bin_dir: String in search_dirs:
			var candidate: String = bin_dir.path_join(term_name)
			if FileAccess.file_exists(candidate) and not DirAccess.dir_exists_absolute(candidate):
				if OS.get_name() == "Windows":
					return candidate
				var perms: int = int(FileAccess.get_unix_permissions(candidate))
				var exec_mask: int = (
					FileAccess.UNIX_EXECUTE_OWNER |
					FileAccess.UNIX_EXECUTE_GROUP |
					FileAccess.UNIX_EXECUTE_OTHER
				)
				if (perms & exec_mask) != 0:
					return candidate
	return ""

## Escapes a filesystem path for safe interpolation inside a POSIX sh command string.
static func _quote_posix_shell_arg(value: String) -> String:
	return "'" + value.replace("'", "'\"'\"'") + "'"

## Builds the terminal emulator executable and arguments for an interactive Portable Git shell on Linux.
## Prepends git_executable_path's bin/ directory to PATH and starts an interactive shell in project_dir.
static func build_linux_git_terminal_command(
	git_executable_path: String,
	project_dir: String,
	terminal_lookup: Callable = Callable(),
	path_env_override: Variant = null
) -> Dictionary:
	var terminal_bin: String = find_linux_terminal(terminal_lookup, path_env_override)
	if terminal_bin.is_empty():
		OgsLogger.warn("tool_launch_failed", {
			"component": "launcher",
			"reason": "linux_terminal_not_found",
			"tool": "git"
		})
		return {
			"success": false,
			"executable": "",
			"args": PackedStringArray(),
			"error_code": LaunchError.TOOL_NOT_FOUND,
			"error_message": "No supported Linux terminal emulator found (checked: %s). Install a supported terminal emulator to launch Portable Git interactively." % ", ".join(LINUX_TERMINAL_EMULATORS)
		}

	var git_bin_dir: String = git_executable_path.get_base_dir()
	var shell_parts: Array[String] = []
	if not git_bin_dir.is_empty():
		shell_parts.append("export PATH=%s:\"$PATH\"" % _quote_posix_shell_arg(git_bin_dir))
	shell_parts.append("cd %s && exec \"${SHELL:-/bin/bash}\" -i" % _quote_posix_shell_arg(project_dir))
	var shell_cmd: String = "; ".join(shell_parts)

	var term_args: PackedStringArray = PackedStringArray()
	var term_name: String = terminal_bin.get_file()
	match term_name:
		"gnome-terminal", "kgx":
			term_args.append("--working-directory=%s" % project_dir)
			term_args.append("--")
			term_args.append("/bin/sh")
			term_args.append("-c")
			term_args.append(shell_cmd)
		"konsole":
			term_args.append("--workdir")
			term_args.append(project_dir)
			term_args.append("-e")
			term_args.append("/bin/sh")
			term_args.append("-c")
			term_args.append(shell_cmd)
		"xfce4-terminal":
			term_args.append("--working-directory=%s" % project_dir)
			term_args.append("-x")
			term_args.append("/bin/sh")
			term_args.append("-c")
			term_args.append(shell_cmd)
		_:
			term_args.append("-e")
			term_args.append("/bin/sh")
			term_args.append("-c")
			term_args.append(shell_cmd)

	return {
		"success": true,
		"executable": terminal_bin,
		"args": term_args,
		"error_code": LaunchError.SUCCESS,
		"error_message": ""
	}

## Resolves the final process executable and arguments for the target OS.
## On Linux, wraps interactive "git" launches inside an installed terminal emulator.
static func _resolve_spawn_command(
	tool_id: String,
	launch_path: String,
	project_dir: String,
	args: PackedStringArray,
	os_name_override: String = "",
	terminal_lookup: Callable = Callable(),
	path_env_override: Variant = null
) -> Dictionary:
	var host_os: String = _get_host_os_name(os_name_override)
	if tool_id == "git" and _is_linux_or_bsd(host_os):
		return build_linux_git_terminal_command(launch_path, project_dir, terminal_lookup, path_env_override)
	return {
		"success": true,
		"executable": launch_path,
		"args": args,
		"error_code": LaunchError.SUCCESS,
		"error_message": ""
	}

## Resolves the Git CLI binary inside project-local ogs_tools/, avoiding git-bash GUI wrappers.
static func _resolve_local_git_cli(
	project_dir: String,
	git_version: String,
	os_name_override: String = ""
) -> String:
	var host_os: String = _get_host_os_name(os_name_override)
	var tools_dir: String = project_dir.path_join("ogs_tools")
	if not PathUtils.is_path_under_root(tools_dir, project_dir, host_os) or not DirAccess.dir_exists_absolute(tools_dir):
		return ""

	var clean_version: String = "" if (git_version.is_empty() or git_version == "?" or git_version == "unknown") else git_version
	var candidate_dirs: Array[String] = []
	if not clean_version.is_empty():
		candidate_dirs.append(tools_dir.path_join("git_%s" % clean_version))
	candidate_dirs.append(tools_dir.path_join("git"))

	var cli_rel_paths: Array[String] = []
	if host_os == "Windows":
		cli_rel_paths = ["cmd/git.exe", "bin/git.exe", "git.exe"]
	else:
		cli_rel_paths = ["bin/git", "cmd/git", "git"]

	for c_dir: String in candidate_dirs:
		if not PathUtils.is_path_under_root(c_dir, project_dir, host_os) or not DirAccess.dir_exists_absolute(c_dir):
			continue
		for rel_cli: String in cli_rel_paths:
			var cli_path: String = c_dir.path_join(rel_cli)
			if PathUtils.is_path_under_root(cli_path, c_dir, host_os) and FileAccess.file_exists(cli_path):
				return cli_path

	var local_git: Dictionary = resolve_local_ogs_tool(project_dir, "git", git_version, host_os)
	if bool(local_git.get("available", false)):
		var resolved_path: String = String(local_git.get("full_path", ""))
		var exe_name: String = resolved_path.get_file().to_lower()
		if not resolved_path.is_empty() and not exe_name.begins_with("git-bash"):
			return resolved_path

	return ""

## Configures portable Git in project's .vscode/settings.json when VSCodium is launched.
## Checks if project's ogs_stack.json contains Git, resolves the Git CLI executable across
## local ogs_tools/ and the Central Library, and sets git.path and git.enabled in .vscode/settings.json.
##
## @param project_dir: Absolute path to the project root
## @param os_name_override: Optional host OS override for cross-platform tests
## @return: bool: True if settings.json was written, false otherwise
static func _configure_vscodium_git(project_dir: String, os_name_override: String = "") -> bool:
	if project_dir.is_empty():
		return false
	
	var stack_path: String = project_dir.path_join("ogs_stack.json")
	if not FileAccess.file_exists(stack_path):
		return false
	
	var file: FileAccess = FileAccess.open(stack_path, FileAccess.READ)
	if file == null:
		return false
	var text: String = file.get_as_text()
	file.close()
	
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return false
	
	var tools: Variant = (parsed as Dictionary).get("tools", [])
	if not (tools is Array):
		return false
	
	var git_found: bool = false
	var git_version: String = ""
	for entry in (tools as Array):
		if entry is Dictionary and String((entry as Dictionary).get("id", "")).to_lower() == "git":
			git_found = true
			git_version = String((entry as Dictionary).get("version", "")).strip_edges()
			break
	
	if not git_found:
		return false
	
	var host_os: String = _get_host_os_name(os_name_override)
	var clean_version: String = "" if (git_version.is_empty() or git_version == "?" or git_version == "unknown") else git_version
	var git_exe: String = _resolve_local_git_cli(project_dir, git_version, host_os)
	if git_exe.is_empty():
		var library: LibraryManager = LibraryManager.new()
		if not clean_version.is_empty():
			git_exe = library.resolve_git_executable(clean_version, host_os)
		if git_exe.is_empty():
			git_exe = library.resolve_git_executable("", host_os)

	if git_exe.is_empty():
		return false
	
	var vscode_dir: String = project_dir.path_join(".vscode")
	if not DirAccess.dir_exists_absolute(vscode_dir):
		var err: int = DirAccess.make_dir_recursive_absolute(vscode_dir)
		if err != OK and not DirAccess.dir_exists_absolute(vscode_dir):
			OgsLogger.warn("vscodium_git_config_dir_failed", {
				"component": "launcher",
				"absolute_path": vscode_dir
			})
			return false
	
	var settings_path: String = vscode_dir.path_join("settings.json")
	var settings: Dictionary = {}
	if FileAccess.file_exists(settings_path):
		var sf: FileAccess = FileAccess.open(settings_path, FileAccess.READ)
		if sf != null:
			var stext: String = sf.get_as_text()
			sf.close()
			var sp: Variant = JSON.parse_string(stext)
			if sp is Dictionary:
				settings = sp as Dictionary
	
	settings["git.path"] = git_exe
	settings["git.enabled"] = true
	
	var out_file: FileAccess = FileAccess.open(settings_path, FileAccess.WRITE)
	if out_file == null:
		OgsLogger.warn("vscodium_git_config_write_failed", {
			"component": "launcher",
			"absolute_path": settings_path
		})
		return false
	
	out_file.store_string(JSON.stringify(settings, "\t") + "\n")
	out_file.close()
	
	OgsLogger.info("vscodium_git_config_applied", {
		"component": "launcher",
		"executable": git_exe.get_file(),
		"project": project_dir.get_file()
	})
	return true
