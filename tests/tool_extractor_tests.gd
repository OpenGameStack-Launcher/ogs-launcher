## ToolExtractor Tests
##
## Unit tests for the ToolExtractor module.
## Tests cover multi-format archive validation across mocked host OSes,
## tarball listing parsing and tar-slip/symlink/hardlink security rejections,
## single-root-prefix stripping, mockable tar and AppImage command orchestration,
## cooperative cancellation and staging cleanup, and Linux .zip Unix permissions.

extends RefCounted
class_name ToolExtractorTests

const PathUtils = preload("res://scripts/utils/path_utils.gd")

func run() -> Dictionary:
	var results: Dictionary = {
		"passed": 0,
		"failed": 0,
		"failures": []
	}

	_cleanup_test_artifacts()

	var tests: Array[Dictionary] = [
		{"name": "test_extract_to_library_returns_dict", "func": test_extract_to_library_returns_dict},
		{"name": "test_extract_fails_with_missing_archive", "func": test_extract_fails_with_missing_archive},
		{"name": "test_extract_fails_with_invalid_parameters", "func": test_extract_fails_with_invalid_parameters},
		{"name": "test_validate_archive_returns_dict", "func": test_validate_archive_returns_dict},
		{"name": "test_validate_archive_fails_for_missing", "func": test_validate_archive_fails_for_missing},
	]

	for test_entry: Dictionary in tests:
		var fn: Callable = test_entry["func"]
		var result: Dictionary = fn.call()
		if bool(result.get("passed", false)):
			results["passed"] += 1
		else:
			results["failed"] += 1
			if result.has("error"):
				results["failures"].append("%s: %s" % [String(test_entry["name"]), String(result["error"])])
			else:
				results["failures"].append("%s: unknown error" % String(test_entry["name"]))

	_test_validate_archive_multi_format_across_os(results)
	_test_extract_rejects_unsupported_and_non_linux_formats(results)
	_test_parse_tar_listing_line_formats(results)
	_test_tar_security_rejects_traversal_and_absolute_paths(results)
	_test_tar_security_rejects_escaping_symlinks_and_hardlinks(results)
	_test_tar_common_root_prefix_strip_components(results)
	_test_tar_extraction_command_orchestration_and_strip_flag(results)
	_test_tar_extraction_stops_before_extract_on_unsafe_listing(results)
	_test_tar_extraction_cancellation_and_inspection_failure(results)
	_test_appimage_extraction_staging_flattening_and_permissions(results)
	_test_appimage_extraction_cleans_staging_on_failure_and_cancellation(results)
	_test_zip_linux_unix_permissions_and_windows_skip(results)
	_test_zip_slip_rejection_still_enforced(results)

	_cleanup_test_artifacts()
	return results

func _expect(condition: bool, message: String, results: Dictionary) -> void:
	if condition:
		results["passed"] += 1
	else:
		results["failed"] += 1
		results["failures"].append(message)

func _create_temp_workspace(prefix: String) -> String:
	var dir_path: String = OS.get_user_data_dir().path_join("%s_%d" % [prefix, Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(dir_path)
	return dir_path

func _write_dummy_file(file_path: String, content: String = "dummy") -> void:
	var parent: String = file_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var file: FileAccess = FileAccess.open(file_path, FileAccess.WRITE)
	if file != null:
		file.store_string(content)
		file.close()

func _recursive_remove_dir(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir != null:
		dir.list_dir_begin()
		var file_name: String = dir.get_next()
		while not file_name.is_empty():
			if file_name != "." and file_name != "..":
				var full_path: String = path.path_join(file_name)
				if dir.is_link(file_name) or not dir.current_is_dir():
					DirAccess.remove_absolute(full_path)
				else:
					_recursive_remove_dir(full_path)
			file_name = dir.get_next()
		dir.list_dir_end()
	DirAccess.remove_absolute(path)

func _cleanup_test_artifacts() -> void:
	var resolver := PathResolver.new()
	var lib_root: String = resolver.get_library_root()
	if not lib_root.is_empty() and DirAccess.dir_exists_absolute(lib_root):
		for tool_id: String in [
			"test_tar_tool", "test_tar_flat", "test_tar_bad",
			"test_appimage_tool", "test_appimage_fail",
			"test_zip_linux", "test_zip_win", "test_zip_slip", "test_invalid_fmt"
		]:
			var tool_dir: String = lib_root.path_join(tool_id)
			if DirAccess.dir_exists_absolute(tool_dir):
				_recursive_remove_dir(tool_dir)

func test_extract_to_library_returns_dict() -> Dictionary:
	var extractor := ToolExtractor.new()
	var result: Dictionary = extractor.extract_to_library("nonexistent.zip", "godot", "4.3")

	if not result.has("success"):
		return {"passed": false, "error": "Result should have 'success' key"}
	if not result.has("error_code"):
		return {"passed": false, "error": "Result should have 'error_code' key"}
	if not result.has("error_message"):
		return {"passed": false, "error": "Result should have 'error_message' key"}
	if not result.has("tool_path"):
		return {"passed": false, "error": "Result should have 'tool_path' key"}
	if not result.has("extracted_files"):
		return {"passed": false, "error": "Result should have 'extracted_files' key"}

	return {"passed": true}

func test_extract_fails_with_missing_archive() -> Dictionary:
	var extractor := ToolExtractor.new()
	var result: Dictionary = extractor.extract_to_library("nonexistent_archive_xyz.zip", "godot", "4.3")

	if bool(result["success"]):
		return {"passed": false, "error": "Should fail for missing archive"}
	if int(result["error_code"]) != ToolExtractor.ExtractionError.SOURCE_NOT_FOUND:
		return {"passed": false, "error": "Should set SOURCE_NOT_FOUND error code"}
	if String(result["error_message"]).is_empty():
		return {"passed": false, "error": "Should set error message"}

	return {"passed": true}

func test_extract_fails_with_invalid_parameters() -> Dictionary:
	var extractor := ToolExtractor.new()

	var result: Dictionary = extractor.extract_to_library("test.zip", "", "4.3")
	if bool(result["success"]):
		return {"passed": false, "error": "Should fail for empty tool_id"}
	if int(result["error_code"]) != ToolExtractor.ExtractionError.INVALID_PARAMETERS:
		return {"passed": false, "error": "Should set INVALID_PARAMETERS error code"}

	result = extractor.extract_to_library("test.zip", "godot", "")
	if bool(result["success"]):
		return {"passed": false, "error": "Should fail for empty version"}
	if int(result["error_code"]) != ToolExtractor.ExtractionError.INVALID_PARAMETERS:
		return {"passed": false, "error": "Should set INVALID_PARAMETERS error code"}

	result = extractor.extract_to_library("test.zip", "../escape", "4.3")
	if bool(result["success"]) or int(result["error_code"]) != ToolExtractor.ExtractionError.INVALID_PARAMETERS:
		return {"passed": false, "error": "Should reject traversal in tool_id"}

	return {"passed": true}

func test_validate_archive_returns_dict() -> Dictionary:
	var extractor := ToolExtractor.new()
	var result: Dictionary = extractor.validate_archive("nonexistent.zip")

	if not result.has("valid"):
		return {"passed": false, "error": "Result should have 'valid' key"}
	if not result.has("error"):
		return {"passed": false, "error": "Result should have 'error' key"}

	return {"passed": true}

func test_validate_archive_fails_for_missing() -> Dictionary:
	var extractor := ToolExtractor.new()
	var result: Dictionary = extractor.validate_archive("nonexistent_file_xyz.zip")

	if bool(result["valid"]):
		return {"passed": false, "error": "Should be invalid for missing file"}
	if String(result["error"]).is_empty():
		return {"passed": false, "error": "Should have error message"}

	return {"passed": true}

func _test_validate_archive_multi_format_across_os(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_fmt")
	var files: Dictionary = {
		"zip": tmp.path_join("godot-4.7.2.zip"),
		"tar_gz": tmp.path_join("vscodium-1.143.tar.gz"),
		"tgz": tmp.path_join("git-2.56.tgz"),
		"tar_xz": tmp.path_join("blender-5.2.tar.xz"),
		"appimage": tmp.path_join("krita-5.3.3.AppImage"),
		"appimage_lower": tmp.path_join("gimp-3.2.4.appimage"),
		"rar": tmp.path_join("bad.rar"),
		"tar": tmp.path_join("raw.tar"),
		"exe": tmp.path_join("installer.exe"),
	}
	for path_key: String in files.keys():
		_write_dummy_file(String(files[path_key]))

	var extractor := ToolExtractor.new()

	# Mocked Windows host: only .zip accepted
	extractor.os_name_provider = func() -> String: return "Windows"
	_expect(bool(extractor.validate_archive(files["zip"])["valid"]), "Windows should accept .zip", results)
	_expect(not bool(extractor.validate_archive(files["tar_gz"])["valid"]), "Windows should reject .tar.gz", results)
	_expect(not bool(extractor.validate_archive(files["tgz"])["valid"]), "Windows should reject .tgz", results)
	_expect(not bool(extractor.validate_archive(files["tar_xz"])["valid"]), "Windows should reject .tar.xz", results)
	_expect(not bool(extractor.validate_archive(files["appimage"])["valid"]), "Windows should reject .AppImage", results)
	_expect(not bool(extractor.validate_archive(files["rar"])["valid"]), "Windows should reject .rar", results)

	# Mocked macOS host: only .zip accepted
	extractor.os_name_provider = func() -> String: return "macOS"
	_expect(bool(extractor.validate_archive(files["zip"])["valid"]), "macOS should accept .zip", results)
	_expect(not bool(extractor.validate_archive(files["tar_xz"])["valid"]), "macOS should reject .tar.xz", results)
	_expect(not bool(extractor.validate_archive(files["appimage"])["valid"]), "macOS should reject .AppImage", results)

	# Mocked Linux host: .zip, .tar.gz, .tgz, .tar.xz, .AppImage accepted; unsupported rejected
	extractor.os_name_provider = func() -> String: return "Linux"
	_expect(bool(extractor.validate_archive(files["zip"])["valid"]), "Linux should accept .zip", results)
	_expect(bool(extractor.validate_archive(files["tar_gz"])["valid"]), "Linux should accept .tar.gz", results)
	_expect(bool(extractor.validate_archive(files["tgz"])["valid"]), "Linux should accept .tgz", results)
	_expect(bool(extractor.validate_archive(files["tar_xz"])["valid"]), "Linux should accept .tar.xz", results)
	_expect(bool(extractor.validate_archive(files["appimage"])["valid"]), "Linux should accept .AppImage", results)
	_expect(bool(extractor.validate_archive(files["appimage_lower"])["valid"]), "Linux should accept lowercase .appimage", results)
	_expect(not bool(extractor.validate_archive(files["rar"])["valid"]), "Linux should reject .rar", results)
	_expect(not bool(extractor.validate_archive(files["tar"])["valid"]), "Linux should reject uncompressed .tar", results)
	_expect(not bool(extractor.validate_archive(files["exe"])["valid"]), "Linux should reject .exe", results)

	_recursive_remove_dir(tmp)

func _test_extract_rejects_unsupported_and_non_linux_formats(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_invalid_extract")
	var tar_path: String = tmp.path_join("blender-5.2.tar.xz")
	var appimage_path: String = tmp.path_join("krita-5.3.AppImage")
	var rar_path: String = tmp.path_join("tool.rar")
	_write_dummy_file(tar_path)
	_write_dummy_file(appimage_path)
	_write_dummy_file(rar_path)

	var extractor := ToolExtractor.new()
	extractor.os_name_provider = func() -> String: return "Windows"

	var win_tar_res: Dictionary = extractor.extract_to_library(tar_path, "test_invalid_fmt", "1.0")
	_expect(not bool(win_tar_res["success"]), "extract_to_library should fail for .tar.xz on Windows", results)
	_expect(int(win_tar_res["error_code"]) == ToolExtractor.ExtractionError.INVALID_ARCHIVE, "Windows .tar.xz should return INVALID_ARCHIVE", results)

	var win_app_res: Dictionary = extractor.extract_to_library(appimage_path, "test_invalid_fmt", "1.0")
	_expect(not bool(win_app_res["success"]), "extract_to_library should fail for .AppImage on Windows", results)
	_expect(int(win_app_res["error_code"]) == ToolExtractor.ExtractionError.INVALID_ARCHIVE, "Windows .AppImage should return INVALID_ARCHIVE", results)

	extractor.os_name_provider = func() -> String: return "Linux"
	var linux_rar_res: Dictionary = extractor.extract_to_library(rar_path, "test_invalid_fmt", "1.0")
	_expect(not bool(linux_rar_res["success"]), "extract_to_library should fail for .rar on Linux", results)
	_expect(int(linux_rar_res["error_code"]) == ToolExtractor.ExtractionError.INVALID_ARCHIVE, "Linux .rar should return INVALID_ARCHIVE", results)

	var target_dir: String = extractor.path_resolver.get_tool_path("test_invalid_fmt", "1.0")
	_expect(not DirAccess.dir_exists_absolute(target_dir), "Invalid archive should not create empty library folder", results)
	_expect(FileAccess.file_exists(tar_path), "Rejected archive should not be deleted", results)

	_recursive_remove_dir(tmp)

func _test_parse_tar_listing_line_formats(results: Dictionary) -> void:
	var file_line: Dictionary = ToolExtractor.parse_tar_listing_line("-rwxr-xr-x 0/0         12345 2026-04-01 10:15 blender-5.2/blender")
	_expect(bool(file_line["valid"]) and String(file_line["type"]) == "-" and String(file_line["raw_path"]) == "blender-5.2/blender", "Should parse GNU regular file line", results)

	var space_line: Dictionary = ToolExtractor.parse_tar_listing_line("-rw-r--r-- root/root 42 2026-04-01 10:15 blender-5.2/my file.txt")
	_expect(bool(space_line["valid"]) and String(space_line["raw_path"]) == "blender-5.2/my file.txt", "Should preserve spaces in GNU tar filename", results)

	var dir_line: Dictionary = ToolExtractor.parse_tar_listing_line("drwxr-xr-x 1000/1000 0 2026-04-01 10:15 blender-5.2/lib/")
	_expect(bool(dir_line["valid"]) and String(dir_line["type"]) == "d" and String(dir_line["raw_path"]) == "blender-5.2/lib/", "Should parse GNU directory line", results)

	var sym_line: Dictionary = ToolExtractor.parse_tar_listing_line("lrwxrwxrwx 0/0 0 2026-04-01 10:15 blender-5.2/lib/libfoo.so -> libfoo.so.1")
	_expect(bool(sym_line["valid"]) and String(sym_line["type"]) == "l" and String(sym_line["raw_path"]) == "blender-5.2/lib/libfoo.so" and String(sym_line["link_target"]) == "libfoo.so.1", "Should parse GNU symlink line", results)

	var hard_gnu_line: Dictionary = ToolExtractor.parse_tar_listing_line("hrwxr-xr-x 0/0 0 2026-04-01 10:15 git/bin/git-upload-pack link to git/bin/git")
	_expect(bool(hard_gnu_line["valid"]) and String(hard_gnu_line["type"]) == "h" and String(hard_gnu_line["raw_path"]) == "git/bin/git-upload-pack" and String(hard_gnu_line["link_target"]) == "git/bin/git", "Should parse GNU hardlink 'link to' line", results)

	var hard_arrow_line: Dictionary = ToolExtractor.parse_tar_listing_line("hrwxr-xr-x 0/0 0 2026-04-01 10:15 git/bin/h -> git/bin/git")
	_expect(bool(hard_arrow_line["valid"]) and String(hard_arrow_line["type"]) == "h" and String(hard_arrow_line["link_target"]) == "git/bin/git", "Should parse hardlink '->' line", results)

	var bsd_line: Dictionary = ToolExtractor.parse_tar_listing_line("-rwxr-xr-x  0 0      0          10 Dec 31  1969 pkg/app")
	_expect(bool(bsd_line["valid"]) and String(bsd_line["raw_path"]) == "pkg/app", "Should parse BSD tar listing format", results)

	var dev_line: Dictionary = ToolExtractor.parse_tar_listing_line("crw-rw-rw- 0/0 1,3 2026-04-01 10:15 dev/null")
	_expect(not bool(dev_line["valid"]), "Should reject character device entry in tar listing", results)

	var fifo_line: Dictionary = ToolExtractor.parse_tar_listing_line("prw-r--r-- 0/0 0 2026-04-01 10:15 pipe_node")
	_expect(not bool(fifo_line["valid"]), "Should reject FIFO entry in tar listing", results)

	var bad_sym: Dictionary = ToolExtractor.parse_tar_listing_line("lrwxrwxrwx 0/0 0 2026-04-01 10:15 pkg/broken_link")
	_expect(not bool(bad_sym["valid"]), "Should reject malformed symlink without target", results)

	var garbage_line: Dictionary = ToolExtractor.parse_tar_listing_line("unexpected unparsed text")
	_expect(not bool(garbage_line["valid"]), "Should reject unrecognized tar listing line", results)

func _test_tar_security_rejects_traversal_and_absolute_paths(results: Dictionary) -> void:
	var target_dir: String = "/tmp/ogs_test_lib/blender/5.2"

	var empty_res: Dictionary = ToolExtractor.inspect_and_validate_tar_listing("", target_dir)
	_expect(not bool(empty_res["valid"]), "Empty tar listing should be rejected", results)

	var abs_slash: String = "-rw-r--r-- 0/0 10 2026-04-01 10:00 /etc/passwd\n"
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(abs_slash, target_dir)["valid"]), "Leading '/' path should be rejected", results)

	var abs_backslash: String = "-rw-r--r-- 0/0 10 2026-04-01 10:00 \\Windows\\win.ini\n"
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(abs_backslash, target_dir)["valid"]), "Leading '\\' path should be rejected", results)

	var drive_colon: String = "-rw-r--r-- 0/0 10 2026-04-01 10:00 C:/evil.txt\n"
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(drive_colon, target_dir)["valid"]), "Windows drive colon should be rejected", results)

	var dotdot_root: String = "-rw-r--r-- 0/0 10 2026-04-01 10:00 ../outside.txt\n"
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(dotdot_root, target_dir)["valid"]), "Leading '..' traversal should be rejected", results)

	var dotdot_nested: String = "-rw-r--r-- 0/0 10 2026-04-01 10:00 pkg/sub/../../../outside.txt\n"
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(dotdot_nested, target_dir)["valid"]), "Nested '..' traversal should be rejected", results)

	var dotdot_backslash: String = "-rw-r--r-- 0/0 10 2026-04-01 10:00 pkg\\..\\..\\outside.txt\n"
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(dotdot_backslash, target_dir)["valid"]), "Backslash '..' traversal should be rejected", results)

	var device_entry: String = "brw-rw---- 0/0 8,0 2026-04-01 10:00 pkg/sda\n"
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(device_entry, target_dir)["valid"]), "Block device entry should be rejected", results)

func _test_tar_security_rejects_escaping_symlinks_and_hardlinks(results: Dictionary) -> void:
	var target_dir: String = "/tmp/ogs_test_lib/blender/5.2"

	# Relative symlink escaping target_dir
	var esc_rel_sym: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/",
		"-rwxr-xr-x 0/0 10 2026-04-01 10:00 pkg/blender",
		"lrwxrwxrwx 0/0 0 2026-04-01 10:00 pkg/sub/escape -> ../../secret"
	])
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(esc_rel_sym, target_dir)["valid"]), "Relative symlink escaping target_dir should be rejected", results)

	# Relative symlink escaping after --strip-components=1 via wrapper name
	var esc_strip_sym: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/",
		"-rwxr-xr-x 0/0 10 2026-04-01 10:00 pkg/blender",
		"lrwxrwxrwx 0/0 0 2026-04-01 10:00 pkg/escape -> ../pkg/blender"
	])
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(esc_strip_sym, target_dir)["valid"]), "Symlink escaping via wrapper name after strip should be rejected", results)

	# Absolute symlink outside target_dir
	var abs_sym: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/",
		"lrwxrwxrwx 0/0 0 2026-04-01 10:00 pkg/etc_link -> /etc/passwd"
	])
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(abs_sym, target_dir)["valid"]), "Absolute symlink outside target_dir should be rejected", results)

	# Escaping hardlink via '..'
	var esc_hard_dotdot: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/",
		"hrwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/h -> ../../etc/shadow"
	])
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(esc_hard_dotdot, target_dir)["valid"]), "Hardlink with '..' traversal should be rejected", results)

	# Escaping hardlink via absolute path
	var esc_hard_abs: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/",
		"hrwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/h link to /etc/shadow"
	])
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(esc_hard_abs, target_dir)["valid"]), "Hardlink to absolute path should be rejected", results)

	# Escaping hardlink targeting outside stripped root
	var esc_hard_root: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/",
		"-rw-r--r-- 0/0 10 2026-04-01 10:00 pkg/file",
		"hrwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/h link to other/file"
	])
	_expect(not bool(ToolExtractor.inspect_and_validate_tar_listing(esc_hard_root, target_dir)["valid"]), "Hardlink outside common root prefix should be rejected", results)

	# Valid internal relative symlinks and internal hardlink
	var valid_links: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/",
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/bin/",
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/lib/",
		"-rwxr-xr-x 0/0 100 2026-04-01 10:00 pkg/bin/git",
		"hrwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/bin/git-upload-pack link to pkg/bin/git",
		"-rw-r--r-- 0/0 200 2026-04-01 10:00 pkg/lib/libfoo.so.1",
		"lrwxrwxrwx 0/0 0 2026-04-01 10:00 pkg/lib/libfoo.so -> libfoo.so.1",
		"lrwxrwxrwx 0/0 0 2026-04-01 10:00 pkg/bin/libfoo.so -> ../lib/libfoo.so.1"
	])
	var valid_res: Dictionary = ToolExtractor.inspect_and_validate_tar_listing(valid_links, target_dir)
	_expect(bool(valid_res["valid"]), "Internal relative symlinks and hardlinks should be accepted", results)
	_expect(int(valid_res["strip_components"]) == 1, "Single root wrapper should yield strip_components=1", results)
	_expect(int(valid_res["file_count"]) == 5, "Non-directory entries should be counted accurately", results)

func _test_tar_common_root_prefix_strip_components(results: Dictionary) -> void:
	var target_dir: String = "/tmp/ogs_test_lib/tool/1.0"

	# Case 1: single wrapper folder with trailing slash
	var single_root: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 blender-5.2-linux-x64/",
		"-rwxr-xr-x 0/0 100 2026-04-01 10:00 blender-5.2-linux-x64/blender",
		"-rw-r--r-- 0/0 50 2026-04-01 10:00 blender-5.2-linux-x64/5.2/data"
	])
	var res1: Dictionary = ToolExtractor.inspect_and_validate_tar_listing(single_root, target_dir)
	_expect(bool(res1["valid"]) and int(res1["strip_components"]) == 1 and String(res1["root_prefix"]) == "blender-5.2-linux-x64/", "Single wrapper folder should set strip_components=1", results)

	# Case 2: single wrapper folder directory entry WITHOUT trailing slash
	var single_root_no_slash: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 blender-5.2-linux-x64",
		"-rwxr-xr-x 0/0 100 2026-04-01 10:00 blender-5.2-linux-x64/blender"
	])
	var res2: Dictionary = ToolExtractor.inspect_and_validate_tar_listing(single_root_no_slash, target_dir)
	_expect(bool(res2["valid"]) and int(res2["strip_components"]) == 1, "Single wrapper dir without trailing slash should still set strip_components=1", results)

	# Case 3: entries at archive root
	var root_files: String = "\n".join([
		"-rwxr-xr-x 0/0 100 2026-04-01 10:00 codium",
		"-rw-r--r-- 0/0 50 2026-04-01 10:00 resources/app/package.json"
	])
	var res3: Dictionary = ToolExtractor.inspect_and_validate_tar_listing(root_files, target_dir)
	_expect(bool(res3["valid"]) and int(res3["strip_components"]) == 0 and String(res3["root_prefix"]).is_empty(), "Root file entries should omit strip_components", results)

	# Case 4: multiple top-level folders
	var multi_root: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 bin/",
		"-rwxr-xr-x 0/0 100 2026-04-01 10:00 bin/git",
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 libexec/",
		"-rwxr-xr-x 0/0 100 2026-04-01 10:00 libexec/git-core/git"
	])
	var res4: Dictionary = ToolExtractor.inspect_and_validate_tar_listing(multi_root, target_dir)
	_expect(bool(res4["valid"]) and int(res4["strip_components"]) == 0, "Multiple top-level folders should omit strip_components", results)

	# Case 5: leading ./ entries without single wrapper
	var dot_multi: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 ./",
		"-rwxr-xr-x 0/0 100 2026-04-01 10:00 ./bin/codium",
		"-rw-r--r-- 0/0 50 2026-04-01 10:00 ./resources/app.asar"
	])
	var res5: Dictionary = ToolExtractor.inspect_and_validate_tar_listing(dot_multi, target_dir)
	_expect(bool(res5["valid"]) and int(res5["strip_components"]) == 0, "Leading ./ with multiple top-level dirs should omit strip_components", results)

	# Case 6: leading ./ entries WITH single wrapper
	var dot_single: String = "\n".join([
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 ./",
		"drwxr-xr-x 0/0 0 2026-04-01 10:00 ./vscodium-1.143/",
		"-rwxr-xr-x 0/0 100 2026-04-01 10:00 ./vscodium-1.143/codium"
	])
	var res6: Dictionary = ToolExtractor.inspect_and_validate_tar_listing(dot_single, target_dir)
	_expect(bool(res6["valid"]) and int(res6["strip_components"]) == 2, "Leading ./ with single wrapper dir should set strip_components=2", results)

func _test_tar_extraction_command_orchestration_and_strip_flag(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_tar_ok")
	var tar_wrapped: String = tmp.path_join("blender-5.2.tar.xz")
	var tar_flat: String = tmp.path_join("git-2.56.tgz")
	_write_dummy_file(tar_wrapped)
	_write_dummy_file(tar_flat)

	# Test 1: wrapped tarball -> passes --strip-components=1 and cleans up archive
	var commands_wrapped: Array[Dictionary] = []
	var progress_events: Array[Array] = []
	var extractor := ToolExtractor.new()
	extractor.os_name_provider = func() -> String: return "Linux"
	extractor.custom_command_runner = func(exe: String, args: PackedStringArray, _on_progress: Callable) -> Dictionary:
		commands_wrapped.append({"exe": exe, "args": Array(args)})
		if args.has("-tvf"):
			return {
				"exit_code": 0,
				"stdout": "drwxr-xr-x 0/0 0 2026-04-01 10:00 blender-5.2/\n-rwxr-xr-x 0/0 100 2026-04-01 10:00 blender-5.2/blender\n-rw-r--r-- 0/0 50 2026-04-01 10:00 blender-5.2/readme.txt\n",
				"stderr": "",
				"cancelled": false
			}
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": false}

	var res_wrapped: Dictionary = extractor.extract_to_library(
		tar_wrapped,
		"test_tar_tool",
		"5.2",
		Callable(),
		func(done: int, total: int) -> void: progress_events.append([done, total])
	)

	var expected_target: String = extractor.path_resolver.get_tool_path("test_tar_tool", "5.2")
	_expect(bool(res_wrapped["success"]), "Wrapped tarball extraction should succeed", results)
	_expect(int(res_wrapped["error_code"]) == ToolExtractor.ExtractionError.SUCCESS, "Tarball extraction should return SUCCESS", results)
	_expect(String(res_wrapped["tool_path"]) == expected_target, "tool_path should match resolved library path", results)
	_expect(int(res_wrapped["extracted_files"]) == 2, "extracted_files should equal 2", results)
	_expect(not FileAccess.file_exists(tar_wrapped), "Source tarball should be cleaned up on success", results)
	_expect(commands_wrapped.size() == 2, "Tarball workflow should invoke inspect then extract commands", results)
	if commands_wrapped.size() == 2:
		var inspect_cmd: Dictionary = commands_wrapped[0]
		var extract_cmd: Dictionary = commands_wrapped[1]
		_expect(String(inspect_cmd["exe"]) == "/bin/tar", "Inspect command should use /bin/tar", results)
		_expect(inspect_cmd["args"] == ["-tvf", tar_wrapped], "Inspect args should be ['-tvf', archive]", results)
		_expect(String(extract_cmd["exe"]) == "/bin/tar", "Extract command should use /bin/tar", results)
		_expect(extract_cmd["args"] == ["-xf", tar_wrapped, "-C", expected_target, "--no-same-owner", "--strip-components=1"], "Extract args should include --no-same-owner and --strip-components=1", results)
	_expect(progress_events.size() == 2 and progress_events[0] == [0, 2] and progress_events[1] == [2, 2], "Progress callback should emit (0, 2) and (2, 2)", results)

	# Test 2: flat/multi-root tarball -> omits --strip-components
	var commands_flat: Array[Dictionary] = []
	extractor.custom_command_runner = func(exe: String, args: PackedStringArray, _on_progress: Callable) -> Dictionary:
		commands_flat.append({"exe": exe, "args": Array(args)})
		if args.has("-tvf"):
			return {
				"exit_code": 0,
				"stdout": "-rwxr-xr-x 0/0 100 2026-04-01 10:00 bin/git\n-rw-r--r-- 0/0 50 2026-04-01 10:00 share/doc.txt\n",
				"stderr": "",
				"cancelled": false
			}
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": false}

	var res_flat: Dictionary = extractor.extract_to_library(tar_flat, "test_tar_flat", "2.56")
	var flat_target: String = extractor.path_resolver.get_tool_path("test_tar_flat", "2.56")
	_expect(bool(res_flat["success"]), "Multi-root .tgz extraction should succeed", results)
	_expect(commands_flat.size() == 2, "Flat tarball should run inspect and extract commands", results)
	if commands_flat.size() == 2:
		var flat_extract_args: Array = commands_flat[1]["args"]
		_expect(flat_extract_args == ["-xf", tar_flat, "-C", flat_target, "--no-same-owner"], "Flat tarball should omit --strip-components", results)

	_recursive_remove_dir(tmp)

func _test_tar_extraction_stops_before_extract_on_unsafe_listing(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_tar_unsafe")
	var tar_bad: String = tmp.path_join("evil.tar.gz")
	_write_dummy_file(tar_bad)

	var invoked_commands: Array[Array] = []
	var extractor := ToolExtractor.new()
	extractor.os_name_provider = func() -> String: return "Linux"
	extractor.custom_command_runner = func(exe: String, args: PackedStringArray, _on_progress: Callable) -> Dictionary:
		invoked_commands.append([exe, Array(args)])
		if args.has("-tvf"):
			return {
				"exit_code": 0,
				"stdout": "drwxr-xr-x 0/0 0 2026-04-01 10:00 pkg/\nlrwxrwxrwx 0/0 0 2026-04-01 10:00 pkg/pwn -> /etc/passwd\n",
				"stderr": "",
				"cancelled": false
			}
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": false}

	var res: Dictionary = extractor.extract_to_library(tar_bad, "test_tar_bad", "1.0")
	var target_dir: String = extractor.path_resolver.get_tool_path("test_tar_bad", "1.0")
	_expect(not bool(res["success"]), "Unsafe tar listing should fail extraction", results)
	_expect(int(res["error_code"]) == ToolExtractor.ExtractionError.EXTRACTION_FAILED, "Unsafe tar listing should return EXTRACTION_FAILED", results)
	_expect(invoked_commands.size() == 1, "Unsafe tar listing must abort BEFORE calling tar -xf", results)
	_expect(not DirAccess.dir_exists_absolute(target_dir), "Failed tar inspection should remove newly created empty target_dir", results)
	_expect(FileAccess.file_exists(tar_bad), "Failed tar extraction should not remove source archive", results)

	_recursive_remove_dir(tmp)

func _test_tar_extraction_cancellation_and_inspection_failure(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_tar_cancel")
	var tar_path: String = tmp.path_join("tool.tar.gz")
	_write_dummy_file(tar_path)

	var extractor := ToolExtractor.new()
	extractor.os_name_provider = func() -> String: return "Linux"

	# 1. Cancel before inspection
	var cmds_pre: Array[Array] = []
	extractor.custom_command_runner = func(exe: String, args: PackedStringArray, _cb: Callable) -> Dictionary:
		cmds_pre.append([exe, Array(args)])
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": false}

	var res_pre: Dictionary = extractor.extract_to_library(tar_path, "test_tar_bad", "1.1", func() -> bool: return true)
	_expect(not bool(res_pre["success"]) and String(res_pre["error_message"]) == "Extraction cancelled", "Pre-cancelled tar extraction should abort", results)
	_expect(cmds_pre.is_empty(), "Pre-cancelled tar extraction should invoke 0 commands", results)

	# 2. Cancel between inspection and extraction
	var cancel_state: Dictionary = {"flag": false}
	var cmds_mid: Array[Array] = []
	extractor.custom_command_runner = func(exe: String, args: PackedStringArray, _cb: Callable) -> Dictionary:
		cmds_mid.append([exe, Array(args)])
		cancel_state["flag"] = true
		return {
			"exit_code": 0,
			"stdout": "-rwxr-xr-x 0/0 100 2026-04-01 10:00 app\n",
			"stderr": "",
			"cancelled": false
		}

	var res_mid: Dictionary = extractor.extract_to_library(tar_path, "test_tar_bad", "1.2", func() -> bool: return bool(cancel_state["flag"]))
	_expect(not bool(res_mid["success"]) and String(res_mid["error_message"]) == "Extraction cancelled", "Mid-cancelled tar extraction should abort before extract", results)
	_expect(cmds_mid.size() == 1, "Mid-cancelled tar extraction should stop after -tvf", results)

	# 3. tar -tvf non-zero exit code
	var cmds_err: Array[Array] = []
	extractor.custom_command_runner = func(exe: String, args: PackedStringArray, _cb: Callable) -> Dictionary:
		cmds_err.append([exe, Array(args)])
		return {"exit_code": 2, "stdout": "", "stderr": "gzip: stdin: not in gzip format", "cancelled": false}

	var res_err: Dictionary = extractor.extract_to_library(tar_path, "test_tar_bad", "1.3")
	_expect(not bool(res_err["success"]) and int(res_err["error_code"]) == ToolExtractor.ExtractionError.EXTRACTION_FAILED, "Corrupt tarball inspection failure should return EXTRACTION_FAILED", results)
	_expect(cmds_err.size() == 1, "Failed tar -tvf must not proceed to tar -xf", results)

	_recursive_remove_dir(tmp)

func _test_appimage_extraction_staging_flattening_and_permissions(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_appimage_ok")
	var appimage_path: String = tmp.path_join("krita-5.3.3-x86_64.AppImage")
	_write_dummy_file(appimage_path, "MOCK_APPIMAGE_ELF_SQUASHFS")

	var extractor := ToolExtractor.new()
	extractor.os_name_provider = func() -> String: return "Linux"

	var target_dir: String = extractor.path_resolver.get_tool_path("test_appimage_tool", "5.3.3")
	var chmod_calls: Array[Dictionary] = []
	var cmd_calls: Array[Dictionary] = []
	var progress_calls: Array[Array] = []
	var observed_staged_under_target: Dictionary = {"ok": false, "had_chmod_before_exec": false}

	extractor.custom_permission_setter = func(path: String, perms: int) -> int:
		chmod_calls.append({"path": path, "perms": perms})
		return OK

	extractor.custom_command_runner = func(exe: String, args: PackedStringArray, _cb: Callable) -> Dictionary:
		cmd_calls.append({"exe": exe, "args": Array(args)})
		var staging_dir: String = exe.get_base_dir()
		observed_staged_under_target["ok"] = (
			PathUtils.is_path_under_root(staging_dir, target_dir) and
			staging_dir.simplify_path() != target_dir.simplify_path() and
			FileAccess.file_exists(exe)
		)
		observed_staged_under_target["had_chmod_before_exec"] = (
			chmod_calls.size() >= 1 and
			String(chmod_calls[0]["path"]) == exe and
			int(chmod_calls[0]["perms"]) == ToolExtractor.UNIX_PERMS_0755
		)
		# Simulate --appimage-extract unpacking into staging_dir/squashfs-root/
		var squash_dir: String = staging_dir.path_join("squashfs-root")
		_write_dummy_file(squash_dir.path_join("AppRun"), "#!/bin/sh\nexec usr/bin/krita\n")
		_write_dummy_file(squash_dir.path_join("usr/bin/krita"), "KRITA_ELF")
		_write_dummy_file(squash_dir.path_join("org.kde.krita.desktop"), "[Desktop Entry]\n")
		return {"exit_code": 0, "stdout": "squashfs-root/AppRun\n", "stderr": "", "cancelled": false}

	var res: Dictionary = extractor.extract_to_library(
		appimage_path,
		"test_appimage_tool",
		"5.3.3",
		Callable(),
		func(done: int, total: int) -> void: progress_calls.append([done, total])
	)

	_expect(bool(res["success"]), "AppImage extraction should succeed", results)
	_expect(int(res["error_code"]) == ToolExtractor.ExtractionError.SUCCESS, "AppImage extraction should return SUCCESS", results)
	_expect(int(res["extracted_files"]) == 3, "AppImage extracted_files should equal 3", results)
	_expect(bool(observed_staged_under_target["ok"]), "Staged AppImage must reside in isolated staging dir under target_dir", results)
	_expect(bool(observed_staged_under_target["had_chmod_before_exec"]), "Staged AppImage must receive 0755 permissions before --appimage-extract", results)
	_expect(cmd_calls.size() == 1 and cmd_calls[0]["args"] == ["--appimage-extract"], "AppImage runner should invoke --appimage-extract", results)

	var apprun_path: String = target_dir.path_join("AppRun")
	_expect(FileAccess.file_exists(apprun_path), "AppRun should be flattened directly into target_dir", results)
	_expect(FileAccess.file_exists(target_dir.path_join("usr/bin/krita")), "Nested usr/bin/krita should be flattened into target_dir", results)
	_expect(FileAccess.file_exists(target_dir.path_join("org.kde.krita.desktop")), "Desktop file should be flattened into target_dir", results)
	_expect(not FileAccess.file_exists(appimage_path), "Source AppImage archive should be cleaned up on success", results)

	# Verify AppRun received 0755 permissions
	var apprun_chmodded: bool = false
	for call_info: Dictionary in chmod_calls:
		if String(call_info["path"]).simplify_path() == apprun_path.simplify_path() and int(call_info["perms"]) == ToolExtractor.UNIX_PERMS_0755:
			apprun_chmodded = true
			break
	_expect(apprun_chmodded, "Flattened AppRun should receive 0755 permissions", results)

	# Verify no staging directory or staged .AppImage remains under target_dir
	var leftover_staging: bool = false
	var target_access: DirAccess = DirAccess.open(target_dir)
	if target_access != null:
		target_access.list_dir_begin()
		var item: String = target_access.get_next()
		while not item.is_empty():
			if item.begins_with(".ogs_appimage_staging") or item.to_lower().ends_with(".appimage"):
				leftover_staging = true
			item = target_access.get_next()
		target_access.list_dir_end()
	_expect(not leftover_staging, "Temporary staging dir and staged AppImage must be removed after extraction", results)
	_expect(not progress_calls.is_empty(), "Progress callback should be invoked during AppImage extraction", results)

	_recursive_remove_dir(tmp)

func _test_appimage_extraction_cleans_staging_on_failure_and_cancellation(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_appimage_fail")
	var appimage_path: String = tmp.path_join("audacity.AppImage")
	_write_dummy_file(appimage_path, "MOCK_APPIMAGE")

	var extractor := ToolExtractor.new()
	extractor.os_name_provider = func() -> String: return "Linux"

	# 1. Command failure (non-zero exit) cleans staging dir
	var seen_staging_dirs: Array[String] = []
	extractor.custom_permission_setter = func(_path: String, _perms: int) -> int: return OK
	extractor.custom_command_runner = func(exe: String, _args: PackedStringArray, _cb: Callable) -> Dictionary:
		seen_staging_dirs.append(exe.get_base_dir())
		return {"exit_code": 127, "stdout": "", "stderr": "exec format error", "cancelled": false}

	var fail_res: Dictionary = extractor.extract_to_library(appimage_path, "test_appimage_fail", "3.7.8")
	_expect(not bool(fail_res["success"]) and int(fail_res["error_code"]) == ToolExtractor.ExtractionError.EXTRACTION_FAILED, "Failed AppImage command should return EXTRACTION_FAILED", results)
	_expect(seen_staging_dirs.size() == 1 and not DirAccess.dir_exists_absolute(seen_staging_dirs[0]), "Failed AppImage command should clean up staging directory", results)

	# 2. Missing squashfs-root cleans staging dir
	extractor.custom_command_runner = func(exe: String, _args: PackedStringArray, _cb: Callable) -> Dictionary:
		seen_staging_dirs.append(exe.get_base_dir())
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": false}

	var missing_sq_res: Dictionary = extractor.extract_to_library(appimage_path, "test_appimage_fail", "3.7.9")
	_expect(not bool(missing_sq_res["success"]) and String(missing_sq_res["error_message"]).contains("squashfs-root"), "Missing squashfs-root should fail cleanly", results)
	_expect(seen_staging_dirs.size() == 2 and not DirAccess.dir_exists_absolute(seen_staging_dirs[1]), "Missing squashfs-root should clean up staging directory", results)

	# 3. Mid-command cancellation cleans staging dir
	var cancel_flag: Dictionary = {"cancelled": false}
	extractor.custom_command_runner = func(exe: String, _args: PackedStringArray, _cb: Callable) -> Dictionary:
		seen_staging_dirs.append(exe.get_base_dir())
		cancel_flag["cancelled"] = true
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": true}

	var cancel_res: Dictionary = extractor.extract_to_library(appimage_path, "test_appimage_fail", "3.8.0", func() -> bool: return bool(cancel_flag["cancelled"]))
	_expect(not bool(cancel_res["success"]) and String(cancel_res["error_message"]) == "Extraction cancelled", "Cancelled AppImage extraction should report Extraction cancelled", results)
	_expect(seen_staging_dirs.size() == 3 and not DirAccess.dir_exists_absolute(seen_staging_dirs[2]), "Cancelled AppImage extraction should clean up staging directory", results)

	# 4. Permission setter failure cleans staging dir
	extractor.custom_permission_setter = func(_path: String, _perms: int) -> int: return ERR_UNAUTHORIZED
	var perm_res: Dictionary = extractor.extract_to_library(appimage_path, "test_appimage_fail", "3.8.1")
	_expect(not bool(perm_res["success"]) and int(perm_res["error_code"]) == ToolExtractor.ExtractionError.EXTRACTION_FAILED, "AppImage chmod failure should fail extraction", results)
	var perm_target: String = extractor.path_resolver.get_tool_path("test_appimage_fail", "3.8.1")
	_expect(not DirAccess.dir_exists_absolute(perm_target), "AppImage chmod failure should clean up staging and empty target dir", results)

	_recursive_remove_dir(tmp)

func _test_zip_linux_unix_permissions_and_windows_skip(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_zip_perms")
	var linux_zip: String = tmp.path_join("godot-4.7.2-linux.zip")
	var win_zip: String = tmp.path_join("godot-4.7.2-win64.zip")

	for zip_path: String in [linux_zip, win_zip]:
		var packer := ZIPPacker.new()
		var open_err: Error = packer.open(zip_path)
		_expect(open_err == OK, "ZIPPacker should open %s" % zip_path.get_file(), results)
		var entries: Dictionary = {
			"godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64": "ELF_BIN",
			"godot-4.7.2/Godot_v4.7.2-stable_linux.64": "ELF_64",
			"godot-4.7.2/run.sh": "#!/bin/sh\n",
			"godot-4.7.2/godot": "ELF_PLAIN",
			"godot-4.7.2/bin/helper": "ELF_HELPER",
			"godot-4.7.2/bin/launch.sh": "#!/bin/sh\n",
			"godot-4.7.2/README.md": "# Readme",
			"godot-4.7.2/README": "Plain doc",
			"godot-4.7.2/ogs_metadata.json": "{}",
			"godot-4.7.2/libfoo.so.1": "SHARED_LIB",
		}
		for entry_name: String in entries.keys():
			packer.start_file(entry_name)
			packer.write_file(String(entries[entry_name]).to_utf8_buffer())
			packer.close_file()
		packer.close()

	# 1. Mocked Linux host applies 0755 to executable candidates in target_dir and target_dir/bin/
	var linux_chmod_paths: Array[String] = []
	var extractor_linux := ToolExtractor.new()
	extractor_linux.os_name_provider = func() -> String: return "Linux"
	extractor_linux.custom_permission_setter = func(path: String, perms: int) -> int:
		if perms == ToolExtractor.UNIX_PERMS_0755:
			linux_chmod_paths.append(path.simplify_path())
		# Return failure on 'helper' to ensure non-fatal warning handling
		if path.ends_with("helper"):
			return ERR_UNAUTHORIZED
		return OK

	var res_linux: Dictionary = extractor_linux.extract_to_library(linux_zip, "test_zip_linux", "4.7.2")
	var linux_target: String = extractor_linux.path_resolver.get_tool_path("test_zip_linux", "4.7.2").simplify_path()
	_expect(bool(res_linux["success"]), "Linux .zip extraction should succeed even if a helper file chmod fails", results)
	_expect(linux_chmod_paths.has(linux_target.path_join("Godot_v4.7.2-stable_linux.x86_64").simplify_path()), ".x86_64 binary should receive 0755", results)
	_expect(linux_chmod_paths.has(linux_target.path_join("Godot_v4.7.2-stable_linux.64").simplify_path()), ".64 binary should receive 0755", results)
	_expect(linux_chmod_paths.has(linux_target.path_join("run.sh").simplify_path()), ".sh script should receive 0755", results)
	_expect(linux_chmod_paths.has(linux_target.path_join("godot").simplify_path()), "Extensionless binary should receive 0755", results)
	_expect(linux_chmod_paths.has(linux_target.path_join("bin/helper").simplify_path()), "bin/helper should be attempted for 0755", results)
	_expect(linux_chmod_paths.has(linux_target.path_join("bin/launch.sh").simplify_path()), "bin/launch.sh should receive 0755", results)
	_expect(not linux_chmod_paths.has(linux_target.path_join("README.md").simplify_path()), "README.md should not be chmodded", results)
	_expect(not linux_chmod_paths.has(linux_target.path_join("README").simplify_path()), "README doc should not be chmodded", results)
	_expect(not linux_chmod_paths.has(linux_target.path_join("ogs_metadata.json").simplify_path()), "JSON file should not be chmodded", results)
	_expect(not linux_chmod_paths.has(linux_target.path_join("libfoo.so.1").simplify_path()), "Shared library should not be chmodded", results)

	# 2. Mocked Windows host does NOT invoke Unix permission setter
	var win_chmod_calls: Array[String] = []
	var extractor_win := ToolExtractor.new()
	extractor_win.os_name_provider = func() -> String: return "Windows"
	extractor_win.custom_permission_setter = func(path: String, _perms: int) -> int:
		win_chmod_calls.append(path)
		return OK

	var res_win: Dictionary = extractor_win.extract_to_library(win_zip, "test_zip_win", "4.7.2")
	_expect(bool(res_win["success"]), "Windows .zip extraction should succeed", results)
	_expect(win_chmod_calls.is_empty(), "Windows .zip extraction should not invoke Unix permission setter", results)

	_recursive_remove_dir(tmp)

func _test_zip_slip_rejection_still_enforced(results: Dictionary) -> void:
	var tmp: String = _create_temp_workspace("test_te_zip_slip")
	var slip_zip: String = tmp.path_join("slip.zip")
	var packer := ZIPPacker.new()
	packer.open(slip_zip)
	packer.start_file("../escaped_payload.txt")
	packer.write_file("bad".to_utf8_buffer())
	packer.close_file()
	packer.close()

	var extractor := ToolExtractor.new()
	var res: Dictionary = extractor.extract_to_library(slip_zip, "test_zip_slip", "1.0")
	_expect(not bool(res["success"]) and int(res["error_code"]) == ToolExtractor.ExtractionError.EXTRACTION_FAILED, "Zip-slip payload should still be rejected", results)
	var escaped_path: String = extractor.path_resolver.get_tool_path("test_zip_slip", "1.0").path_join("../escaped_payload.txt").simplify_path()
	_expect(not FileAccess.file_exists(escaped_path), "Zip-slip payload must not write outside target_dir", results)

	_recursive_remove_dir(tmp)
