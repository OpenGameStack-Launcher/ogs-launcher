extends RefCounted
class_name ToolLauncherTests
const OgsConfigScript = preload("res://scripts/config/ogs_config.gd")

## Unit tests for ToolLauncher process spawning logic.
##
## Note: These tests focus on error handling and argument building.
## Actual process spawning is tested manually to avoid side effects.

func run() -> Dictionary:
	var results := {"passed": 0, "failed": 0, "failures": []}
	
	_test_missing_path_field(results)
	_test_empty_path_field(results)
	_test_empty_project_dir(results)
	_test_tool_not_found(results)
	_test_godot_arguments(results)
	_test_blender_arguments(results)
	_test_unknown_tool_arguments(results)
	_test_absolute_path_handling(results)
	_test_relative_path_handling(results)
	_test_path_traversal_blocked(results)
	_test_find_existing_godot_project(results)
	_test_create_godot_project_when_missing(results)
	_test_resolve_ogs_project_name_from_stack(results)
	_test_sha256_mismatch(results)
	_test_sha256_invalid(results)
	_test_offline_injection_failure(results)
	_test_get_executable_extension(results)
	_test_is_platform_supported(results)
	_test_is_executable_filename(results)
	_test_is_console_binary_name(results)
	_test_find_executable_deprioritizes_console(results)
	_test_git_arguments(results)
	_test_vscodium_arguments(results)
	_test_git_vscodium_executable_discovery(results)
	_test_vscodium_git_settings_injection(results)
	_test_find_first_project_godot_skips_ogs_tools(results)
	_test_resolve_local_ogs_tool(results)
	_test_launch_local_ogs_tools_and_force_offline(results)
	_test_vscodium_git_linux_and_local_cli_preference(results)
	_test_linux_apprun_and_gimp_discovery(results)
	_test_linux_git_terminal_command_and_missing_terminal(results)
	_test_pre_launch_unix_permission_guard(results)
	_test_library_metadata_path_traversal_rejected(results)
	
	return results

func _expect(condition: bool, message: String, results: Dictionary) -> void:
	if condition:
		results["passed"] += 1
	else:
		results["failed"] += 1
		results["failures"].append(message)

func _test_missing_path_field(results: Dictionary) -> void:
	## Validates that missing 'path' field resolves from library (and fails if not in library).
	var tool_entry = {"id": "godot", "version": "4.3"}
	var result = ToolLauncher.launch(tool_entry, "C:/Projects/test")
	
	# Since path is omitted, launcher attempts library resolution
	# In test environment with no library, this should return TOOL_NOT_FOUND
	_expect(not result["success"], "missing path with no library should fail", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.TOOL_NOT_FOUND, 
		"missing path should attempt library resolution and return TOOL_NOT_FOUND", results)
	_expect(result["pid"] == -1, "failed launch should return pid -1", results)

func _test_empty_path_field(results: Dictionary) -> void:
	## Validates that empty 'path' field returns TOOL_PATH_MISSING error.
	var tool_entry = {"id": "godot", "version": "4.3", "path": ""}
	var result = ToolLauncher.launch(tool_entry, "C:/Projects/test")
	
	_expect(not result["success"], "empty path should fail", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.TOOL_PATH_MISSING, 
		"empty path should return TOOL_PATH_MISSING", results)

func _test_empty_project_dir(results: Dictionary) -> void:
	## Validates that empty project directory returns INVALID_PROJECT_DIR error.
	var tool_entry = {"id": "godot", "version": "4.3", "path": "tools/godot.exe"}
	var result = ToolLauncher.launch(tool_entry, "")
	
	_expect(not result["success"], "empty project dir should fail", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.INVALID_PROJECT_DIR, 
		"empty project dir should return INVALID_PROJECT_DIR", results)

func _test_tool_not_found(results: Dictionary) -> void:
	## Validates that non-existent tool path returns TOOL_NOT_FOUND error.
	var tool_entry = {"id": "godot", "version": "4.3", "path": "tools/nonexistent.exe"}
	var result = ToolLauncher.launch(tool_entry, "C:/Projects/test")
	
	_expect(not result["success"], "nonexistent tool should fail", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.TOOL_NOT_FOUND, 
		"nonexistent tool should return TOOL_NOT_FOUND", results)

func _test_godot_arguments(results: Dictionary) -> void:
	## Validates that Godot tool launches in editor mode with project path.
	var args = ToolLauncher._build_launch_arguments("godot", "C:/Projects/MyGame")
	
	_expect(args.size() == 3, "godot should get 3 args (--editor + --path + dir)", results)
	_expect(args[0] == "--editor", "first arg should be --editor", results)
	_expect(args[1] == "--path", "second arg should be --path", results)
	_expect(args[2] == "C:/Projects/MyGame", "third arg should be project dir", results)

func _test_blender_arguments(results: Dictionary) -> void:
	## Validates that Blender tool receives no special arguments.
	var args = ToolLauncher._build_launch_arguments("blender", "C:/Projects/MyGame")
	
	_expect(args.size() == 0, "blender should get no special args", results)

func _test_unknown_tool_arguments(results: Dictionary) -> void:
	## Validates that unknown tools receive no special arguments.
	var args = ToolLauncher._build_launch_arguments("krita", "C:/Projects/MyGame")
	
	_expect(args.size() == 0, "unknown tool should get no special args", results)

func _test_absolute_path_handling(results: Dictionary) -> void:
	## Validates that absolute paths are rejected.
	var tool_entry = {"id": "test", "version": "1.0", "path": "C:/absolute/path/test.exe"}
	var result = ToolLauncher.launch(tool_entry, "C:/Projects/MyGame")
	
	_expect(not result["success"], "nonexistent absolute path should fail", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.TOOL_PATH_ABSOLUTE,
		"absolute paths should be rejected", results)

func _test_relative_path_handling(results: Dictionary) -> void:
	## Validates that relative paths are joined with project directory.
	var tool_entry = {"id": "test", "version": "1.0", "path": "tools/relative.exe"}
	var result = ToolLauncher.launch(tool_entry, "C:/Projects/MyGame")
	
	_expect(not result["success"], "nonexistent relative path should fail", results)
	_expect(result["error_message"].find("C:/Projects/MyGame/tools/relative.exe") != -1, 
		"error should show joined relative path", results)

func _test_path_traversal_blocked(results: Dictionary) -> void:
	## Validates that path traversal outside the project root is blocked.
	var tool_entry = {"id": "test", "version": "1.0", "path": "../outside.exe"}
	var result = ToolLauncher.launch(tool_entry, "C:/Projects/MyGame")
	_expect(not result["success"], "path traversal should fail", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.TOOL_PATH_OUTSIDE_ROOT,
		"path traversal should return TOOL_PATH_OUTSIDE_ROOT", results)

func _test_find_existing_godot_project(results: Dictionary) -> void:
	## Validates existing nested project.godot paths are detected for launch.
	var project_dir = ProjectSettings.globalize_path("user://tool_launcher_existing_project")
	var godot_dir = project_dir.path_join("game")
	var project_file = godot_dir.path_join("project.godot")
	DirAccess.make_dir_recursive_absolute(godot_dir)
	var file = FileAccess.open(project_file, FileAccess.WRITE)
	if file:
		file.store_string("config_version=5\n\n[application]\nconfig/name=\"Existing\"\n")
		file.close()

	var resolve_result = ToolLauncher._resolve_godot_project_dir(project_dir)
	_expect(resolve_result["success"], "existing godot project should resolve", results)
	_expect(String(resolve_result["launch_project_dir"]) == godot_dir,
		"existing project should launch from nested game directory", results)
	_expect(not resolve_result["created"], "existing project should not be recreated", results)

func _test_create_godot_project_when_missing(results: Dictionary) -> void:
	## Validates missing Godot project files are created under game/.
	var project_dir = ProjectSettings.globalize_path("user://tool_launcher_create_project")
	DirAccess.make_dir_recursive_absolute(project_dir)
	var existing_root_project = project_dir.path_join("project.godot")
	if FileAccess.file_exists(existing_root_project):
		DirAccess.remove_absolute(existing_root_project)
	var existing_game_project = project_dir.path_join("game").path_join("project.godot")
	if FileAccess.file_exists(existing_game_project):
		DirAccess.remove_absolute(existing_game_project)
	var existing_source_project = project_dir.path_join("project_source").path_join("project.godot")
	if FileAccess.file_exists(existing_source_project):
		DirAccess.remove_absolute(existing_source_project)
	var stack_path = project_dir.path_join("ogs_stack.json")
	var stack_file = FileAccess.open(stack_path, FileAccess.WRITE)
	if stack_file:
		stack_file.store_string(JSON.stringify({
			"schema_version": 1,
			"stack_name": "My OGS Project",
			"tools": []
		}))
		stack_file.close()

	var resolve_result = ToolLauncher._resolve_godot_project_dir(project_dir)
	var expected_launch_dir = project_dir.path_join("game")
	var created_project = expected_launch_dir.path_join("project.godot")
	_expect(resolve_result["success"], "missing godot project should be created", results)
	_expect(String(resolve_result["launch_project_dir"]) == expected_launch_dir,
		"created project should launch from game directory", results)
	_expect(resolve_result["created"], "creation flag should be true", results)
	_expect(FileAccess.file_exists(created_project), "project.godot should exist after creation", results)

	var created_file = FileAccess.open(created_project, FileAccess.READ)
	if created_file:
		var created_text = created_file.get_as_text()
		created_file.close()
		_expect(created_text.find("config/name=\"My OGS Project\"") != -1,
			"created project.godot should use stack_name", results)
	else:
		_expect(false, "created project.godot should be readable", results)

func _test_resolve_ogs_project_name_from_stack(results: Dictionary) -> void:
	## Validates ogs_stack.json stack_name is preferred for Godot project naming.
	var project_dir = ProjectSettings.globalize_path("user://tool_launcher_stack_name")
	DirAccess.make_dir_recursive_absolute(project_dir)
	var stack_path = project_dir.path_join("ogs_stack.json")
	var stack_file = FileAccess.open(stack_path, FileAccess.WRITE)
	if stack_file:
		stack_file.store_string(JSON.stringify({
			"schema_version": 1,
			"stack_name": "Named From Stack"
		}))
		stack_file.close()

	var resolved_name = ToolLauncher._resolve_ogs_project_name(project_dir)
	_expect(resolved_name == "Named From Stack", "stack_name should be resolved from ogs_stack.json", results)

func _test_sha256_mismatch(results: Dictionary) -> void:
	## Validates sha256 mismatch is detected before spawning tools.
	var project_dir = ProjectSettings.globalize_path("user://tool_launcher_tests")
	var rel_path = "tools/mock_tool.bin"
	var full_path = project_dir.path_join(rel_path)
	DirAccess.make_dir_recursive_absolute(full_path.get_base_dir())
	var file = FileAccess.open(full_path, FileAccess.WRITE)
	if file:
		file.store_string("mock")
		file.close()
	var tool_entry = {
		"id": "test",
		"version": "1.0",
		"path": rel_path,
		"sha256": "0".repeat(64)
	}
	var result = ToolLauncher.launch(tool_entry, project_dir)
	_expect(not result["success"], "sha256 mismatch should fail", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.TOOL_HASH_MISMATCH,
		"sha256 mismatch should return TOOL_HASH_MISMATCH", results)

func _test_sha256_invalid(results: Dictionary) -> void:
	## Validates invalid sha256 values are rejected.
	var project_dir = ProjectSettings.globalize_path("user://tool_launcher_tests")
	var rel_path = "tools/mock_tool_invalid.bin"
	var full_path = project_dir.path_join(rel_path)
	DirAccess.make_dir_recursive_absolute(full_path.get_base_dir())
	var file = FileAccess.open(full_path, FileAccess.WRITE)
	if file:
		file.store_string("mock")
		file.close()
	var tool_entry = {
		"id": "test",
		"version": "1.0",
		"path": rel_path,
		"sha256": "not-a-hash"
	}
	var result = ToolLauncher.launch(tool_entry, project_dir)
	_expect(not result["success"], "invalid sha256 should fail", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.TOOL_HASH_INVALID,
		"invalid sha256 should return TOOL_HASH_INVALID", results)

func _test_offline_injection_failure(results: Dictionary) -> void:
	## Verifies offline injection errors are surfaced when config write fails.
	var tool_entry = {"id": "godot", "version": "4.3", "path": "tools/missing.exe"}
	var config = OgsConfigScript.from_dict({"offline_mode": true})
	OfflineEnforcer.apply_config(config)
	var result = ToolLauncher.launch(tool_entry, "C:/Projects/MyGame")
	_expect(not result["success"], "offline launch should fail on bad config", results)
	_expect(result["error_code"] == ToolLauncher.LaunchError.OFFLINE_CONFIG_FAILED or result["error_code"] == ToolLauncher.LaunchError.TOOL_NOT_FOUND,
		"offline errors should be surfaced", results)
	OfflineEnforcer.apply_config(OgsConfigScript.from_dict({"offline_mode": false}))

func _test_get_executable_extension(results: Dictionary) -> void:
	## Validates _get_executable_extension returns platform-appropriate value.
	var ext = ToolLauncher._get_executable_extension()
	var os_name = OS.get_name()
	if os_name == "Windows":
		_expect(ext == ".exe", "_get_executable_extension should return .exe on Windows", results)
	elif os_name == "macOS":
		_expect(ext == ".app", "_get_executable_extension should return .app on macOS", results)
	elif os_name in ["Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]:
		_expect(ext == "", "_get_executable_extension should return empty string on Linux/BSD", results)
	else:
		# On unsupported platforms the extension defaults to empty
		_expect(ext == "", "_get_executable_extension should return empty string on unsupported platform", results)

func _test_is_platform_supported(results: Dictionary) -> void:
	## Validates _is_platform_supported returns true on known platforms.
	var supported = ToolLauncher._is_platform_supported()
	var os_name = OS.get_name()
	if os_name in ["Windows", "Linux", "macOS", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]:
		_expect(supported, "_is_platform_supported should be true on %s" % os_name, results)
	else:
		_expect(not supported, "_is_platform_supported should be false on unknown platform %s" % os_name, results)

func _test_is_executable_filename(results: Dictionary) -> void:
	## Validates _is_executable_filename correctly identifies executables per platform.
	var os_name = OS.get_name()
	if os_name == "Windows":
		_expect(ToolLauncher._is_executable_filename("godot.exe"),
			"godot.exe should be executable on Windows", results)
		_expect(not ToolLauncher._is_executable_filename("godot.txt"),
			"godot.txt should not be executable on Windows", results)
		_expect(not ToolLauncher._is_executable_filename("blender"),
			"blender (no ext) should not be executable on Windows", results)
	elif os_name == "macOS":
		_expect(ToolLauncher._is_executable_filename("Godot.app"),
			"Godot.app should be executable on macOS", results)
		_expect(not ToolLauncher._is_executable_filename("Godot.exe"),
			"Godot.exe should not be executable on macOS", results)
	elif os_name in ["Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]:
		_expect(ToolLauncher._is_executable_filename("godot"),
			"godot (no ext) should be executable on Linux/BSD", results)
		_expect(ToolLauncher._is_executable_filename("Godot_v4.7.2-stable_linux.x86_64"),
			"versioned binary with dots should be executable on Linux/BSD", results)
		_expect(not ToolLauncher._is_executable_filename("libgodot.so"),
			"libgodot.so should not be executable on Linux/BSD", results)
		_expect(not ToolLauncher._is_executable_filename("config.json"),
			"config.json should not be executable on Linux/BSD", results)

func _test_is_console_binary_name(results: Dictionary) -> void:
	## Validates _is_console_binary_name properly matches console suffixes and tokens.
	_expect(ToolLauncher._is_console_binary_name("godot_console.exe"), "godot_console.exe should be identified as console", results)
	_expect(ToolLauncher._is_console_binary_name("Godot_v4.7.2-stable_win64_console.exe"), "Godot console binary should be identified as console", results)
	_expect(ToolLauncher._is_console_binary_name("godot.windows.editor.x86_64.console.exe"), "godot console wrapper should be identified", results)
	_expect(ToolLauncher._is_console_binary_name("godot_console"), "godot_console (no ext) should be identified as console", results)
	_expect(not ToolLauncher._is_console_binary_name("godot.exe"), "godot.exe should not be identified as console", results)
	_expect(not ToolLauncher._is_console_binary_name("blender.exe"), "blender.exe should not be identified as console", results)
	_expect(not ToolLauncher._is_console_binary_name("krita.exe"), "krita.exe should not be identified as console", results)

func _test_find_executable_deprioritizes_console(results: Dictionary) -> void:
	## Validates that _find_executable_in_directory prefers GUI executables over console wrappers.
	var test_dir = "user://test_console_filter_" + str(Time.get_ticks_msec())
	DirAccess.make_dir_recursive_absolute(test_dir)
	var ext = ToolLauncher._get_executable_extension()
	
	# Create both a console wrapper and a GUI binary
	var console_bin = test_dir.path_join("godot_console" + ext)
	var gui_bin = test_dir.path_join("godot" + ext)
	
	var f1 = FileAccess.open(console_bin, FileAccess.WRITE)
	if f1 != null:
		f1.store_string("mock")
		f1.close()
	var f2 = FileAccess.open(gui_bin, FileAccess.WRITE)
	if f2 != null:
		f2.store_string("mock")
		f2.close()
		
	var resolved = ToolLauncher._find_executable_in_directory(test_dir, "godot")
	_expect(resolved.get_file() == ("godot" + ext), "Should prioritize non-console GUI executable over console wrapper", results)
	
	# Clean up
	DirAccess.remove_absolute(console_bin)
	DirAccess.remove_absolute(gui_bin)
	DirAccess.remove_absolute(test_dir)

func _test_git_arguments(results: Dictionary) -> void:
	## Validates that Git tool receives --cd=<project_dir> on Windows and empty args on Linux.
	var win_args: PackedStringArray = ToolLauncher._build_launch_arguments("git", "C:/Projects/MyGame", "", "Windows")
	_expect(win_args.size() == 1, "git on Windows should get 1 arg", results)
	_expect(win_args[0] == "--cd=C:/Projects/MyGame", "git Windows arg should be --cd=<project_dir>", results)

	var linux_args: PackedStringArray = ToolLauncher._build_launch_arguments("git", "/home/dev/MyGame", "", "Linux")
	_expect(linux_args.is_empty(), "git on Linux should not emit --cd arg directly", results)

func _test_vscodium_arguments(results: Dictionary) -> void:
	## Validates that VSCodium receives project dir, optional target file, and --no-sandbox on Linux.
	var win_no_file: PackedStringArray = ToolLauncher._build_launch_arguments("vscodium", "C:/Projects/MyGame", "", "Windows")
	_expect(win_no_file.size() == 1, "vscodium on Windows without target should get 1 arg", results)
	_expect(win_no_file[0] == "C:/Projects/MyGame", "vscodium Windows arg should be project_dir", results)
	
	var win_with_file: PackedStringArray = ToolLauncher._build_launch_arguments("vscodium", "C:/Projects/MyGame", "src/main.gd", "Windows")
	_expect(win_with_file.size() == 2, "vscodium on Windows with target should get 2 args", results)
	_expect(win_with_file[0] == "C:/Projects/MyGame", "vscodium first arg should be project_dir", results)
	_expect(win_with_file[1] == "src/main.gd", "vscodium second arg should be target_file", results)

	var linux_no_file: PackedStringArray = ToolLauncher._build_launch_arguments("vscodium", "/home/dev/MyGame", "", "Linux")
	_expect(linux_no_file.size() == 2, "vscodium on Linux without target should include --no-sandbox", results)
	_expect(linux_no_file[0] == "--no-sandbox", "vscodium Linux first arg should be --no-sandbox", results)
	_expect(linux_no_file[1] == "/home/dev/MyGame", "vscodium Linux second arg should be project_dir", results)

	var linux_with_file: PackedStringArray = ToolLauncher._build_launch_arguments("vscodium", "/home/dev/MyGame", "src/main.gd", "Linux")
	_expect(linux_with_file.size() == 3, "vscodium on Linux with target should include --no-sandbox + dir + target", results)
	_expect(linux_with_file[0] == "--no-sandbox", "vscodium Linux first arg should be --no-sandbox", results)
	_expect(linux_with_file[1] == "/home/dev/MyGame", "vscodium Linux second arg should be project_dir", results)
	_expect(linux_with_file[2] == "src/main.gd", "vscodium Linux third arg should be target_file", results)

func _test_git_vscodium_executable_discovery(results: Dictionary) -> void:
	## Validates executable fallback discovery for git and vscodium.
	var test_dir = "user://test_exe_discovery_%s" % str(Time.get_ticks_msec())
	var abs_test_dir = ProjectSettings.globalize_path(test_dir)
	var ext = ToolLauncher._get_executable_extension()
	
	# Test git-bash fallback
	var git_dir = abs_test_dir.path_join("git_tool")
	DirAccess.make_dir_recursive_absolute(git_dir)
	var git_bash = git_dir.path_join("git-bash" + ext)
	var f = FileAccess.open(git_bash, FileAccess.WRITE)
	if f: f.store_string("dummy"); f.close()
	var found_git = ToolLauncher._find_executable_in_directory(git_dir, "git")
	_expect(found_git == git_bash, "should discover git-bash in git tool dir", results)
	
	# Test cmd/git fallback
	var git_cmd_dir = abs_test_dir.path_join("git_cmd_tool")
	DirAccess.make_dir_recursive_absolute(git_cmd_dir.path_join("cmd"))
	var git_cmd = git_cmd_dir.path_join("cmd").path_join("git" + ext)
	f = FileAccess.open(git_cmd, FileAccess.WRITE)
	if f: f.store_string("dummy"); f.close()
	var found_git_cmd = ToolLauncher._find_executable_in_directory(git_cmd_dir, "git")
	_expect(found_git_cmd == git_cmd, "should discover cmd/git in git tool dir", results)

	# Test VSCodium fallback
	var vscodium_dir = abs_test_dir.path_join("vscodium_tool")
	DirAccess.make_dir_recursive_absolute(vscodium_dir)
	var codium_exe = vscodium_dir.path_join("VSCodium" + ext)
	f = FileAccess.open(codium_exe, FileAccess.WRITE)
	if f: f.store_string("dummy"); f.close()
	var found_codium = ToolLauncher._find_executable_in_directory(vscodium_dir, "vscodium")
	_expect(found_codium == codium_exe, "should discover VSCodium in tool dir", results)
	
	# Clean up test directories
	DirAccess.remove_absolute(git_bash)
	DirAccess.remove_absolute(git_cmd)
	DirAccess.remove_absolute(codium_exe)
	DirAccess.remove_absolute(git_cmd_dir.path_join("cmd"))
	DirAccess.remove_absolute(git_cmd_dir)
	DirAccess.remove_absolute(git_dir)
	DirAccess.remove_absolute(vscodium_dir)
	DirAccess.remove_absolute(abs_test_dir)

func _test_vscodium_git_settings_injection(results: Dictionary) -> void:
	## Validates that launching VSCodium automatically configures portable Git in .vscode/settings.json.
	var test_proj = "user://test_vscodium_proj_%s" % str(Time.get_ticks_msec())
	var abs_test_proj = ProjectSettings.globalize_path(test_proj)
	DirAccess.make_dir_recursive_absolute(abs_test_proj)
	
	# Create a mock library root using OGS_LIBRARY_ROOT
	var test_lib = "user://test_vscodium_lib_%s" % str(Time.get_ticks_msec())
	var abs_test_lib = ProjectSettings.globalize_path(test_lib)
	var git_install_dir = abs_test_lib.path_join("git").path_join("2.56.0.4")
	DirAccess.make_dir_recursive_absolute(git_install_dir.path_join("cmd"))
	var mock_git_exe = git_install_dir.path_join("cmd").path_join("git.exe")
	var f = FileAccess.open(mock_git_exe, FileAccess.WRITE)
	if f: f.store_string("mock git"); f.close()
	
	# Create ogs_stack.json with git and vscodium
	var stack_path = abs_test_proj.path_join("ogs_stack.json")
	var stack_content = {
		"schema_version": 1,
		"stack_name": "Test Code Stack",
		"tools": [
			{"id": "git", "version": "2.56.0.4"},
			{"id": "vscodium", "version": "1.143.17232"}
		]
	}
	f = FileAccess.open(stack_path, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(stack_content)); f.close()
	
	# Pre-seed existing .vscode/settings.json with custom preference
	var vscode_dir = abs_test_proj.path_join(".vscode")
	DirAccess.make_dir_recursive_absolute(vscode_dir)
	var settings_path = vscode_dir.path_join("settings.json")
	var initial_settings = {"editor.fontSize": 14}
	f = FileAccess.open(settings_path, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(initial_settings)); f.close()
	
	# Set OGS_LIBRARY_ROOT
	var prev_lib = OS.get_environment("OGS_LIBRARY_ROOT")
	OS.set_environment("OGS_LIBRARY_ROOT", abs_test_lib)
	
	var configured = ToolLauncher._configure_vscodium_git(abs_test_proj, "Windows")
	OS.set_environment("OGS_LIBRARY_ROOT", prev_lib)
	
	_expect(configured, "vscodium git configuration should succeed", results)
	_expect(FileAccess.file_exists(settings_path), ".vscode/settings.json should exist", results)
	
	f = FileAccess.open(settings_path, FileAccess.READ)
	if f:
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		_expect(parsed is Dictionary, "settings.json should be valid JSON dictionary", results)
		if parsed is Dictionary:
			_expect(int(parsed.get("editor.fontSize", 0)) == 14, "pre-existing settings should be preserved", results)
			_expect(parsed.get("git.path") == mock_git_exe, "git.path should point to portable git.exe", results)
			_expect(parsed.get("git.enabled") == true, "git.enabled should be true", results)
	else:
		_expect(false, "settings.json should be readable", results)
	
	# Cleanup
	DirAccess.remove_absolute(settings_path)
	DirAccess.remove_absolute(vscode_dir)
	DirAccess.remove_absolute(stack_path)
	DirAccess.remove_absolute(abs_test_proj)
	DirAccess.remove_absolute(mock_git_exe)
	DirAccess.remove_absolute(git_install_dir.path_join("cmd"))
	DirAccess.remove_absolute(git_install_dir)
	DirAccess.remove_absolute(abs_test_lib.path_join("git"))
	DirAccess.remove_absolute(abs_test_lib)

func _test_find_first_project_godot_skips_ogs_tools(results: Dictionary) -> void:
	## Validates that recursive search for project.godot skips ogs_tools/ but finds it in other directories.
	var project_dir = ProjectSettings.globalize_path("user://tool_launcher_skip_ogs_tools_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(project_dir)

	# 1. Place a project.godot inside ogs_tools/embedded_godot/
	var ogs_tools_godot = project_dir.path_join("ogs_tools/embedded_godot")
	DirAccess.make_dir_recursive_absolute(ogs_tools_godot)
	var f1 = FileAccess.open(ogs_tools_godot.path_join("project.godot"), FileAccess.WRITE)
	if f1:
		f1.store_string("config_version=5\n\n[application]\nconfig/name=\"Embedded\"\n")
		f1.close()

	# If there is no other project.godot, _find_first_project_godot should return empty (not the one in ogs_tools)
	var found_empty = ToolLauncher._find_first_project_godot(project_dir, 3, 0)
	_expect(found_empty.is_empty(), "_find_first_project_godot should skip ogs_tools directory", results)

	# 2. Place a valid project.godot in developer tools/ directory: should be found because tools/ is not skipped!
	var dev_tools_dir = project_dir.path_join("tools/game_sub")
	DirAccess.make_dir_recursive_absolute(dev_tools_dir)
	var f2 = FileAccess.open(dev_tools_dir.path_join("project.godot"), FileAccess.WRITE)
	if f2:
		f2.store_string("config_version=5\n\n[application]\nconfig/name=\"DevToolsGodot\"\n")
		f2.close()

	var found_dev = ToolLauncher._find_first_project_godot(project_dir, 3, 0)
	_expect(found_dev == dev_tools_dir.path_join("project.godot"), "_find_first_project_godot should find project.godot inside tools/ directory", results)

	# Cleanup
	DirAccess.remove_absolute(dev_tools_dir.path_join("project.godot"))
	DirAccess.remove_absolute(dev_tools_dir)
	DirAccess.remove_absolute(project_dir.path_join("tools"))
	DirAccess.remove_absolute(ogs_tools_godot.path_join("project.godot"))
	DirAccess.remove_absolute(ogs_tools_godot)
	DirAccess.remove_absolute(project_dir.path_join("ogs_tools"))
	DirAccess.remove_absolute(project_dir)

func _test_resolve_local_ogs_tool(results: Dictionary) -> void:
	## Validates resolve_local_ogs_tool functionality with metadata, fallback, and security checks.
	var test_id = str(Time.get_ticks_msec())
	var project_dir = ProjectSettings.globalize_path("user://test_tl_resolve_%s" % test_id)
	DirAccess.make_dir_recursive_absolute(project_dir)

	# 1. Missing ogs_tools dir
	var res_missing = ToolLauncher.resolve_local_ogs_tool(project_dir, "godot", "4.7.2")
	_expect(not res_missing["available"], "resolve should return not available when ogs_tools missing", results)

	# 2. ogs_tools exists but specific tool folder missing
	var ogs_tools_dir = project_dir.path_join("ogs_tools")
	DirAccess.make_dir_recursive_absolute(ogs_tools_dir)
	var res_folder_missing = ToolLauncher.resolve_local_ogs_tool(project_dir, "godot", "4.7.2")
	_expect(not res_folder_missing["available"], "resolve should return not available when tool folder missing", results)

	# 3. Local tool folder with ogs_metadata.json
	var godot_dir = ogs_tools_dir.path_join("godot_4.7.2")
	DirAccess.make_dir_recursive_absolute(godot_dir)
	var bin_name = "godot.exe" if OS.get_name() == "Windows" else "godot"
	var bin_path = godot_dir.path_join(bin_name)
	var bf = FileAccess.open(bin_path, FileAccess.WRITE)
	bf.store_string("binary")
	bf.close()

	var meta_path = godot_dir.path_join("ogs_metadata.json")
	var mf = FileAccess.open(meta_path, FileAccess.WRITE)
	mf.store_string(JSON.stringify({"executable_path": bin_name}))
	mf.close()

	var res_meta = ToolLauncher.resolve_local_ogs_tool(project_dir, "godot", "4.7.2")
	_expect(res_meta["available"], "resolve should succeed via ogs_metadata.json", results)
	_expect(res_meta["full_path"] == bin_path, "resolved full_path should match executable", results)

	# 4. Local tool folder without metadata (fallback search)
	var blender_dir = ogs_tools_dir.path_join("blender_4.2")
	DirAccess.make_dir_recursive_absolute(blender_dir)
	var blender_bin_name = "blender.exe" if OS.get_name() == "Windows" else "blender"
	var blender_bin = blender_dir.path_join(blender_bin_name)
	var bbf = FileAccess.open(blender_bin, FileAccess.WRITE)
	bbf.store_string("blender")
	bbf.close()

	var res_fallback = ToolLauncher.resolve_local_ogs_tool(project_dir, "blender", "4.2")
	_expect(res_fallback["available"], "resolve should succeed via fallback search", results)
	_expect(res_fallback["full_path"] == blender_bin, "resolved fallback path should match binary", results)

	# 5. Security: Path escape rejection
	var res_escape = ToolLauncher.resolve_local_ogs_tool(project_dir, "../escaping_tool", "1.0")
	_expect(not res_escape["available"], "path escaping tool should not be available", results)

	_cleanup_dir_recursive(project_dir)

func _test_launch_local_ogs_tools_and_force_offline(results: Dictionary) -> void:
	## Validates launch() behavior for local ogs_tools and strict force_offline blocking.
	var test_id = str(Time.get_ticks_msec())
	var project_dir = ProjectSettings.globalize_path("user://test_tl_launch_fo_%s" % test_id)
	DirAccess.make_dir_recursive_absolute(project_dir)

	var config_path = project_dir.path_join("ogs_config.json")

	# 1. Force offline = true, tool missing from ogs_tools/
	# Must return TOOL_NOT_FOUND and block Central Library fallback
	var cf = FileAccess.open(config_path, FileAccess.WRITE)
	cf.store_string(JSON.stringify({
		"schema_version": OgsConfig.CURRENT_SCHEMA_VERSION,
		"offline_mode": true,
		"force_offline": true
	}))
	cf.close()

	var missing_tool_entry = {"id": "godot", "version": "4.7.2"}
	var res_blocked = ToolLauncher.launch(missing_tool_entry, project_dir)
	_expect(not res_blocked["success"], "launch should fail when tool missing from ogs_tools and force_offline=true", results)
	_expect(res_blocked["error_code"] == ToolLauncher.LaunchError.TOOL_NOT_FOUND, "error code should be TOOL_NOT_FOUND", results)
	_expect(res_blocked["error_message"].contains("force_offline"), "error message should mention force_offline blocking", results)

	# 2. Force offline = true, tool PRESENT in ogs_tools/<id>_<version>/
	# Populated mock binary
	var godot_dir = project_dir.path_join("ogs_tools").path_join("godot_4.7.2")
	DirAccess.make_dir_recursive_absolute(godot_dir)
	var bin_name = "godot.exe" if OS.get_name() == "Windows" else "godot"
	var bin_path = godot_dir.path_join(bin_name)
	var bf = FileAccess.open(bin_path, FileAccess.WRITE)
	bf.store_string("mock")
	bf.close()

	var res_local = ToolLauncher.launch(missing_tool_entry, project_dir)
	_expect(res_local["error_code"] != ToolLauncher.LaunchError.TOOL_NOT_FOUND, "local tool should be found in ogs_tools", results)

	# 3. Force offline = false, tool missing from ogs_tools/
	# Should fall back to Central Library (which in test env doesn't have it, but returns normal library not found message)
	var cf2 = FileAccess.open(config_path, FileAccess.WRITE)
	cf2.store_string(JSON.stringify({
		"schema_version": OgsConfig.CURRENT_SCHEMA_VERSION,
		"offline_mode": false,
		"force_offline": false
	}))
	cf2.close()

	var res_fallback = ToolLauncher.launch({"id": "nonexistent_tool", "version": "1.0"}, project_dir)
	_expect(not res_fallback["success"], "nonexistent tool should fail", results)
	_expect(res_fallback["error_code"] == ToolLauncher.LaunchError.TOOL_NOT_FOUND, "error code should be TOOL_NOT_FOUND", results)
	_expect(not res_fallback["error_message"].contains("force_offline"), "error message should not mention force_offline when disabled", results)

	_cleanup_dir_recursive(project_dir)

func _test_vscodium_git_linux_and_local_cli_preference(results: Dictionary) -> void:
	## Verifies _configure_vscodium_git resolves bin/git on Linux and prefers CLI binaries over git-bash in local ogs_tools/.
	var test_id: String = str(Time.get_ticks_usec())
	var proj_dir: String = ProjectSettings.globalize_path("user://test_vscodium_git_cross_%s" % test_id)
	var lib_dir: String = ProjectSettings.globalize_path("user://test_vscodium_lib_cross_%s" % test_id)
	DirAccess.make_dir_recursive_absolute(proj_dir)
	DirAccess.make_dir_recursive_absolute(lib_dir)

	# 1. Central Library Linux dugite-native bin/git + fallback when pinned version is missing
	var lib_git_bin: String = lib_dir.path_join("git/2.56.0.4/bin/git")
	DirAccess.make_dir_recursive_absolute(lib_git_bin.get_base_dir())
	var f_lib: FileAccess = FileAccess.open(lib_git_bin, FileAccess.WRITE)
	if f_lib != null:
		f_lib.store_string("linux git")
		f_lib.close()

	var stack_path: String = proj_dir.path_join("ogs_stack.json")
	var f_stack: FileAccess = FileAccess.open(stack_path, FileAccess.WRITE)
	if f_stack != null:
		f_stack.store_string(JSON.stringify({
			"schema_version": 1,
			"stack_name": "LinuxCodeStack",
			"tools": [
				{"id": "git", "version": "2.55.0"},
				{"id": "vscodium", "version": "1.143.17232"}
			]
		}))
		f_stack.close()

	var prev_lib: String = OS.get_environment("OGS_LIBRARY_ROOT")
	OS.set_environment("OGS_LIBRARY_ROOT", lib_dir)
	var linux_lib_ok: bool = ToolLauncher._configure_vscodium_git(proj_dir, "Linux")
	OS.set_environment("OGS_LIBRARY_ROOT", prev_lib)
	_expect(linux_lib_ok, "Linux _configure_vscodium_git should succeed using Central Library bin/git fallback", results)

	var settings_path: String = proj_dir.path_join(".vscode/settings.json")
	var rf1: FileAccess = FileAccess.open(settings_path, FileAccess.READ)
	if rf1 != null:
		var parsed1: Variant = JSON.parse_string(rf1.get_as_text())
		rf1.close()
		_expect(parsed1 is Dictionary and String((parsed1 as Dictionary).get("git.path", "")) == lib_git_bin, "Linux Central Library should write bin/git to git.path", results)

	# 2. Local ogs_tools/ on Windows with both git-bash.exe (and ogs_metadata.json pointing to it) and cmd/git.exe
	var local_win_git_dir: String = proj_dir.path_join("ogs_tools/git_2.55.0")
	DirAccess.make_dir_recursive_absolute(local_win_git_dir.path_join("cmd"))
	var local_win_bash: String = local_win_git_dir.path_join("git-bash.exe")
	var local_win_cli: String = local_win_git_dir.path_join("cmd/git.exe")
	for p: String in [local_win_bash, local_win_cli]:
		var fw: FileAccess = FileAccess.open(p, FileAccess.WRITE)
		if fw != null:
			fw.store_string("win")
			fw.close()
	var fm: FileAccess = FileAccess.open(local_win_git_dir.path_join("ogs_metadata.json"), FileAccess.WRITE)
	if fm != null:
		fm.store_string(JSON.stringify({"executable_path": "git-bash.exe"}))
		fm.close()

	OS.set_environment("OGS_LIBRARY_ROOT", lib_dir)
	var win_local_ok: bool = ToolLauncher._configure_vscodium_git(proj_dir, "Windows")
	OS.set_environment("OGS_LIBRARY_ROOT", prev_lib)
	_expect(win_local_ok, "Windows _configure_vscodium_git should succeed with local ogs_tools/", results)
	var rf2: FileAccess = FileAccess.open(settings_path, FileAccess.READ)
	if rf2 != null:
		var parsed2: Variant = JSON.parse_string(rf2.get_as_text())
		rf2.close()
		_expect(parsed2 is Dictionary and String((parsed2 as Dictionary).get("git.path", "")) == local_win_cli, "Local Windows ogs_tools must pick cmd/git.exe rather than git-bash.exe", results)

	# 3. Local ogs_tools/ on Linux with bin/git
	var local_linux_cli: String = local_win_git_dir.path_join("bin/git")
	DirAccess.make_dir_recursive_absolute(local_linux_cli.get_base_dir())
	var fl: FileAccess = FileAccess.open(local_linux_cli, FileAccess.WRITE)
	if fl != null:
		fl.store_string("linux")
		fl.close()
	OS.set_environment("OGS_LIBRARY_ROOT", lib_dir)
	var linux_local_ok: bool = ToolLauncher._configure_vscodium_git(proj_dir, "Linux")
	OS.set_environment("OGS_LIBRARY_ROOT", prev_lib)
	_expect(linux_local_ok, "Linux _configure_vscodium_git should succeed with local ogs_tools/", results)
	var rf3: FileAccess = FileAccess.open(settings_path, FileAccess.READ)
	if rf3 != null:
		var parsed3: Variant = JSON.parse_string(rf3.get_as_text())
		rf3.close()
		_expect(parsed3 is Dictionary and String((parsed3 as Dictionary).get("git.path", "")) == local_linux_cli, "Local Linux ogs_tools must pick bin/git", results)

	# 4. Local ogs_tools/ containing ONLY git-bash.exe and no CLI binary must skip git-bash and fall back cleanly
	DirAccess.remove_absolute(local_win_cli)
	DirAccess.remove_absolute(local_linux_cli)
	OS.set_environment("OGS_LIBRARY_ROOT", lib_dir)
	var reject_bash_ok: bool = ToolLauncher._configure_vscodium_git(proj_dir, "Windows")
	OS.set_environment("OGS_LIBRARY_ROOT", prev_lib)
	_expect(not reject_bash_ok, "Windows _configure_vscodium_git must never write git-bash.exe into settings.json", results)

	_cleanup_dir_recursive(proj_dir)
	_cleanup_dir_recursive(lib_dir)

func _test_linux_apprun_and_gimp_discovery(results: Dictionary) -> void:
	## Verifies AppRun discovery for unpacked AppImages and explicit gimp discovery across platforms.
	var base_dir: String = ProjectSettings.globalize_path("user://test_apprun_gimp_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(base_dir)

	# 1. AppRun prioritized on Linux for krita, gimp, audacity, and generic tool IDs
	for tid: String in ["krita", "gimp", "audacity", "custom_appimage"]:
		var tool_dir: String = base_dir.path_join(tid + "_apprun")
		DirAccess.make_dir_recursive_absolute(tool_dir.path_join("bin"))
		var apprun_path: String = tool_dir.path_join("AppRun")
		var bin_path: String = tool_dir.path_join("bin").path_join(tid)
		for p: String in [apprun_path, bin_path]:
			var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
			if f != null:
				f.store_string("mock")
				f.close()
		var found: String = ToolLauncher._find_executable_in_directory(tool_dir, tid, "Linux")
		_expect(found == apprun_path, "Linux discovery for %s should recognize AppRun" % tid, results)

	# 2. Explicit gimp branch without AppRun recognizes bin/gimp and gimp on Linux and Windows
	var gimp_bin_dir: String = base_dir.path_join("gimp_bin")
	DirAccess.make_dir_recursive_absolute(gimp_bin_dir.path_join("bin"))
	var gimp_linux_bin: String = gimp_bin_dir.path_join("bin/gimp")
	var gimp_win_bin: String = gimp_bin_dir.path_join("bin/gimp.exe")
	for p: String in [gimp_linux_bin, gimp_win_bin]:
		var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
		if f != null:
			f.store_string("mock")
			f.close()
	_expect(ToolLauncher._find_executable_in_directory(gimp_bin_dir, "gimp", "Linux") == gimp_linux_bin, "Linux gimp branch should discover bin/gimp", results)
	_expect(ToolLauncher._find_executable_in_directory(gimp_bin_dir, "gimp", "Windows") == gimp_win_bin, "Windows gimp branch should discover bin/gimp.exe", results)

	var gimp_root_dir: String = base_dir.path_join("gimp_root")
	DirAccess.make_dir_recursive_absolute(gimp_root_dir)
	var gimp_linux_root: String = gimp_root_dir.path_join("gimp")
	var gimp_win_root: String = gimp_root_dir.path_join("gimp.exe")
	for p: String in [gimp_linux_root, gimp_win_root]:
		var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
		if f != null:
			f.store_string("mock")
			f.close()
	_expect(ToolLauncher._find_executable_in_directory(gimp_root_dir, "gimp", "Linux") == gimp_linux_root, "Linux gimp branch should discover root gimp", results)
	_expect(ToolLauncher._find_executable_in_directory(gimp_root_dir, "gimp", "Windows") == gimp_win_root, "Windows gimp branch should discover root gimp.exe", results)

	_cleanup_dir_recursive(base_dir)

func _test_linux_git_terminal_command_and_missing_terminal(results: Dictionary) -> void:
	## Verifies Linux terminal preference order, PATH prepending, project_dir quoting, and missing-terminal error handling.
	# 1. Preference order: x-terminal-emulator wins over gnome-terminal, konsole, xterm
	var seen_order: Array[String] = []
	var order_lookup: Callable = func(term_name: String) -> bool:
		seen_order.append(term_name)
		return term_name == "konsole" or term_name == "xterm"
	var chosen_term: String = ToolLauncher.find_linux_terminal(order_lookup)
	_expect(chosen_term == "konsole", "find_linux_terminal should follow preference order and pick konsole before xterm (got: %s)" % chosen_term, results)
	_expect(seen_order == ["x-terminal-emulator", "gnome-terminal", "kgx", "konsole"], "find_linux_terminal should probe terminals in strict preference order", results)

	# 2. PATH scanning via path_env_override picks x-terminal-emulator when present
	var fake_bin_dir: String = ProjectSettings.globalize_path("user://test_term_bin_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(fake_bin_dir)
	var xterm_emu: String = fake_bin_dir.path_join("x-terminal-emulator")
	var fx: FileAccess = FileAccess.open(xterm_emu, FileAccess.WRITE)
	if fx != null:
		fx.store_string("#!/bin/sh\n")
		fx.close()
	if OS.get_name() != "Windows":
		FileAccess.set_unix_permissions(xterm_emu, ToolLauncher.UNIX_PERMS_0755 as FileAccess.UnixPermissionFlags)
	var found_from_path: String = ToolLauncher.find_linux_terminal(Callable(), fake_bin_dir)
	_expect(found_from_path == xterm_emu, "find_linux_terminal should locate executable in PATH", results)
	_cleanup_dir_recursive(fake_bin_dir)

	# 3. Command construction for gnome-terminal / konsole / xterm with spaces and single quotes in project_dir
	var git_exe: String = "/home/dev/.config/ogs-launcher/library/git/2.56.0/bin/git"
	var proj_dir: String = "/home/dev/O'Neill's Game"
	var gnome_cmd: Dictionary = ToolLauncher.build_linux_git_terminal_command(
		git_exe,
		proj_dir,
		func(t: String) -> String: return "/usr/bin/gnome-terminal" if t == "gnome-terminal" else ""
	)
	_expect(bool(gnome_cmd.get("success", false)), "gnome-terminal command build should succeed", results)
	_expect(String(gnome_cmd.get("executable", "")) == "/usr/bin/gnome-terminal", "gnome-terminal executable path should match", results)
	var g_args: PackedStringArray = gnome_cmd.get("args", PackedStringArray()) as PackedStringArray
	_expect(g_args.size() == 5 and g_args[0] == "--working-directory=" + proj_dir and g_args[1] == "--" and g_args[2] == "/bin/sh" and g_args[3] == "-c", "gnome-terminal args should use --working-directory and -- /bin/sh -c", results)
	_expect(g_args[4].contains("/home/dev/.config/ogs-launcher/library/git/2.56.0/bin") and g_args[4].contains("PATH=") and g_args[4].contains("exec \"${SHELL:-/bin/bash}\" -i"), "gnome-terminal shell command should prepend git bin/ to PATH and start interactive shell", results)
	_expect(g_args[4].contains("O'\"'\"'Neill'\"'\"'s Game"), "POSIX quoting should escape single quotes in project_dir", results)

	var konsole_cmd: Dictionary = ToolLauncher.build_linux_git_terminal_command(
		git_exe,
		proj_dir,
		func(t: String) -> bool: return t == "konsole"
	)
	var k_args: PackedStringArray = konsole_cmd.get("args", PackedStringArray()) as PackedStringArray
	_expect(k_args.size() >= 5 and k_args[0] == "--workdir" and k_args[1] == proj_dir and k_args[2] == "-e", "konsole args should pass --workdir <dir> -e", results)

	var xfce_cmd: Dictionary = ToolLauncher.build_linux_git_terminal_command(
		git_exe,
		proj_dir,
		func(t: String) -> bool: return t == "xfce4-terminal"
	)
	var xf_args: PackedStringArray = xfce_cmd.get("args", PackedStringArray()) as PackedStringArray
	_expect(xf_args.size() >= 5 and xf_args[0] == "--working-directory=" + proj_dir and xf_args[1] == "-x", "xfce4-terminal args should use -x", results)

	# 4. Missing terminal emulator returns clear LaunchError without spawning
	var no_term_cmd: Dictionary = ToolLauncher.build_linux_git_terminal_command(
		git_exe,
		proj_dir,
		func(_t: String) -> bool: return false
	)
	_expect(not bool(no_term_cmd.get("success", true)), "missing terminal should fail cleanly", results)
	_expect(int(no_term_cmd.get("error_code", -1)) == ToolLauncher.LaunchError.TOOL_NOT_FOUND, "missing terminal should return TOOL_NOT_FOUND", results)
	_expect(String(no_term_cmd.get("error_message", "")).contains("terminal emulator"), "missing terminal error message should be descriptive", results)

	# 5. End-to-end ToolLauncher.launch for git on mocked Linux with and without terminal
	var e2e_proj: String = ProjectSettings.globalize_path("user://test_linux_git_e2e_%d" % Time.get_ticks_usec())
	var local_git_exe: String = e2e_proj.path_join("ogs_tools/git_2.56.0/bin/git")
	DirAccess.make_dir_recursive_absolute(local_git_exe.get_base_dir())
	var fg: FileAccess = FileAccess.open(local_git_exe, FileAccess.WRITE)
	if fg != null:
		fg.store_string("git")
		fg.close()

	var spawned_calls: Array[Dictionary] = []
	var spawner: Callable = func(exe: String, args: PackedStringArray) -> int:
		spawned_calls.append({"exe": exe, "args": args})
		return 1234
	var no_terminal: Callable = func(_t: String) -> bool: return false
	var get_0755: Callable = func(_p: String) -> int: return 493
	var missing_res: Dictionary = ToolLauncher.launch(
		{"id": "git", "version": "2.56.0"},
		e2e_proj,
		"",
		{
			"os_name": "Linux",
			"terminal_lookup": no_terminal,
			"permission_getter": get_0755,
			"process_spawner": spawner
		}
	)
	_expect(not bool(missing_res["success"]) and int(missing_res["pid"]) == -1 and int(missing_res["error_code"]) == ToolLauncher.LaunchError.TOOL_NOT_FOUND, "launch without Linux terminal must return failure with pid -1", results)
	_expect(spawned_calls.is_empty(), "process_spawner must not be invoked when no Linux terminal exists", results)

	var find_xterm: Callable = func(t: String) -> String: return "/usr/bin/xterm" if t == "xterm" else ""
	var get_0644: Callable = func(_p: String) -> int: return 420
	var set_ok: Callable = func(_p: String, _perms: int) -> int: return OK
	var spawner_ok: Callable = func(exe: String, args: PackedStringArray) -> int:
		spawned_calls.append({"exe": exe, "args": args})
		return 4321
	var ok_res: Dictionary = ToolLauncher.launch(
		{"id": "git", "version": "2.56.0"},
		e2e_proj,
		"",
		{
			"os_name": "Linux",
			"terminal_lookup": find_xterm,
			"permission_getter": get_0644,
			"permission_setter": set_ok,
			"process_spawner": spawner_ok
		}
	)
	_expect(bool(ok_res["success"]) and int(ok_res["pid"]) == 4321, "launch with Linux terminal should succeed via terminal emulator", results)
	_expect(spawned_calls.size() == 1 and String(spawned_calls[0]["exe"]) == "/usr/bin/xterm", "spawned executable must be resolved terminal emulator, not bin/git", results)

	_cleanup_dir_recursive(e2e_proj)

func _test_pre_launch_unix_permission_guard(results: Dictionary) -> void:
	## Verifies pre-launch Unix execute permission check/repair and failure handling.
	# 1. Missing UNIX_EXECUTE_OWNER (0644 = 420) gets repaired preserving read/write bits (0744 = 484)
	var set_calls: Array[Dictionary] = []
	var record_setter: Callable = func(p: String, perms: int) -> int:
		set_calls.append({"path": p, "perms": perms})
		return OK
	var perms_0644: int = FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_READ_GROUP | FileAccess.UNIX_READ_OTHER
	var get_perms_0644: Callable = func(_p: String) -> int: return perms_0644
	var repair_res: Dictionary = ToolLauncher.ensure_unix_execute_permission(
		"/tmp/tools/krita/AppRun",
		"Linux",
		get_perms_0644,
		record_setter
	)
	_expect(bool(repair_res["success"]) and bool(repair_res["changed"]), "missing execute bit should trigger permission repair", results)
	var expected_0744: int = FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER | FileAccess.UNIX_READ_GROUP | FileAccess.UNIX_READ_OTHER
	_expect(set_calls.size() == 1 and int(set_calls[0]["perms"]) == expected_0744, "repaired permissions should add UNIX_EXECUTE_OWNER while preserving read/write bits", results)

	# 2. Zero permission mask falls back to 0755 (493)
	set_calls.clear()
	var get_perms_zero: Callable = func(_p: String) -> int: return 0
	var zero_res: Dictionary = ToolLauncher.ensure_unix_execute_permission(
		"/tmp/tools/godot",
		"Linux",
		get_perms_zero,
		record_setter
	)
	_expect(bool(zero_res["success"]) and set_calls.size() == 1 and int(set_calls[0]["perms"]) == ToolLauncher.UNIX_PERMS_0755, "zero permission mask should fall back to 0755", results)

	# 3. Already executable (0755) does not invoke permission_setter
	set_calls.clear()
	var get_perms_0755: Callable = func(_p: String) -> int: return ToolLauncher.UNIX_PERMS_0755
	var already_ok_res: Dictionary = ToolLauncher.ensure_unix_execute_permission(
		"/tmp/tools/blender",
		"Linux",
		get_perms_0755,
		record_setter
	)
	_expect(bool(already_ok_res["success"]) and not bool(already_ok_res["changed"]) and set_calls.is_empty(), "already executable file should not call permission_setter", results)

	# 4. Permission update failure reports failure and error code cleanly
	var get_perms_read: Callable = func(_p: String) -> int: return FileAccess.UNIX_READ_OWNER
	var fail_setter: Callable = func(_p: String, _perms: int) -> int: return ERR_UNAUTHORIZED
	var fail_res: Dictionary = ToolLauncher.ensure_unix_execute_permission(
		"/tmp/tools/readonly_tool",
		"Linux",
		get_perms_read,
		fail_setter
	)
	_expect(not bool(fail_res["success"]) and int(fail_res["error_code"]) == ERR_UNAUTHORIZED, "permission setter error should propagate cleanly", results)

	# 5. Windows skips permission check entirely
	var getter_called: Array[bool] = [false]
	var track_getter: Callable = func(_p: String) -> int:
		getter_called[0] = true
		return 0
	var win_setter: Callable = func(_p: String, _perms: int) -> int: return OK
	var win_res: Dictionary = ToolLauncher.ensure_unix_execute_permission(
		"C:/Tools/godot.exe",
		"Windows",
		track_getter,
		win_setter
	)
	_expect(bool(win_res["success"]) and not bool(win_res["changed"]) and not getter_called[0], "Windows should skip Unix permission guard", results)

	# 6. Real filesystem check when running natively on Unix/Linux
	if OS.get_name() != "Windows":
		var tmp_bin: String = ProjectSettings.globalize_path("user://test_real_chmod_%d" % Time.get_ticks_usec())
		var fb: FileAccess = FileAccess.open(tmp_bin, FileAccess.WRITE)
		if fb != null:
			fb.store_string("#!/bin/sh\n")
			fb.close()
		var non_exec: int = FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_READ_GROUP | FileAccess.UNIX_READ_OTHER
		FileAccess.set_unix_permissions(tmp_bin, non_exec as FileAccess.UnixPermissionFlags)
		var real_res: Dictionary = ToolLauncher.ensure_unix_execute_permission(tmp_bin)
		var updated_perms: int = int(FileAccess.get_unix_permissions(tmp_bin))
		DirAccess.remove_absolute(tmp_bin)
		_expect(bool(real_res["success"]) and (updated_perms & FileAccess.UNIX_EXECUTE_OWNER) != 0, "native Unix file should receive UNIX_EXECUTE_OWNER", results)

func _test_library_metadata_path_traversal_rejected(results: Dictionary) -> void:
	## Verifies Central Library ogs_metadata.json executable_path cannot escape tool_dir.
	var lib_dir: String = ProjectSettings.globalize_path("user://test_lib_escape_%d" % Time.get_ticks_usec())
	var tool_dir: String = lib_dir.path_join("godot/4.7.2")
	var outside_bin: String = lib_dir.path_join("evil_outside")
	DirAccess.make_dir_recursive_absolute(tool_dir)
	var fe: FileAccess = FileAccess.open(outside_bin, FileAccess.WRITE)
	if fe != null:
		fe.store_string("evil")
		fe.close()
	var fm: FileAccess = FileAccess.open(tool_dir.path_join("ogs_metadata.json"), FileAccess.WRITE)
	if fm != null:
		fm.store_string(JSON.stringify({"executable_path": "../../evil_outside"}))
		fm.close()

	var prev_lib: String = OS.get_environment("OGS_LIBRARY_ROOT")
	OS.set_environment("OGS_LIBRARY_ROOT", lib_dir)
	var lib: LibraryManager = LibraryManager.new()
	var res: Dictionary = ToolLauncher._resolve_tool_from_library(lib, "godot", "4.7.2", "Linux")
	OS.set_environment("OGS_LIBRARY_ROOT", prev_lib)
	_expect(not bool(res["success"]), "Central Library metadata traversal must be rejected", results)
	_cleanup_dir_recursive(lib_dir)

static func _cleanup_dir_recursive(path: String) -> void:
	if path.is_empty() or not DirAccess.dir_exists_absolute(path):
		return
	var dir = DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name = dir.get_next()
	while name != "":
		if name != "." and name != "..":
			var item_path = path.path_join(name)
			if dir.current_is_dir():
				_cleanup_dir_recursive(item_path)
			else:
				DirAccess.remove_absolute(item_path)
		name = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)

