## MirrorHydratorTests: Unit tests for MirrorHydrator behavior.

extends RefCounted
class_name MirrorHydratorTests

const MirrorHydratorScript = preload("res://scripts/mirror/mirror_hydrator.gd")
const MirrorRepositoryScript = preload("res://scripts/mirror/mirror_repository.gd")
const CryptoUtils = preload("res://scripts/utils/crypto_utils.gd")

class SpyMirrorExtractor:
	extends ToolExtractor
	var captured_archive_paths: Array[String] = []
	var staged_files_existed: Array[bool] = []

	func extract_to_library(archive_path: String, tool_id: String, version: String, _is_cancelled_callback: Callable = Callable(), _progress_callback: Callable = Callable()) -> Dictionary:
		captured_archive_paths.append(archive_path)
		staged_files_existed.append(FileAccess.file_exists(archive_path))
		var target_dir: String = path_resolver.get_tool_path(tool_id, version)
		DirAccess.make_dir_recursive_absolute(target_dir)
		return {
			"success": true,
			"error_code": ExtractionError.SUCCESS,
			"error_message": "",
			"tool_path": target_dir,
			"extracted_files": 1
		}

func run() -> Dictionary:
	## Runs MirrorHydrator unit tests.
	## Returns:
	## Dictionary: {"passed": int, "failed": int, "failures": Array[String]}
	var results: Dictionary = {"passed": 0, "failed": 0, "failures": []}
	_cleanup_library()
	_test_missing_repository(results)
	_test_dual_os_local_hydration_and_metadata(results)
	_test_legacy_schema_v1_fallback_and_metadata(results)
	_test_staging_preserves_archive_suffixes(results)
	_cleanup_library()
	return results

func _expect(condition: bool, message: String, results: Dictionary) -> void:
	## Records test assertions.
	if condition:
		results["passed"] += 1
	else:
		results["failed"] += 1
		results["failures"].append(message)

func _test_missing_repository(results: Dictionary) -> void:
	## Hydration should fail if repository.json is missing.
	var temp_root: String = OS.get_user_data_dir().path_join("mirror_test_missing")
	if not DirAccess.dir_exists_absolute(temp_root):
		DirAccess.make_dir_recursive_absolute(temp_root)
	var hydrator: MirrorHydrator = MirrorHydratorScript.new(temp_root)
	var result: Dictionary = hydrator.hydrate([
		{"tool_id": "godot", "version": "4.3"}
	])
	_expect(result["success"] == false, "hydration should fail without repository.json", results)
	_expect(result["failed_count"] == 1, "failed_count should be 1", results)
	_recursive_remove_dir(temp_root)

func _test_dual_os_local_hydration_and_metadata(results: Dictionary) -> void:
	## Local mirror hydration should select host-platform entry and write ogs_metadata.json.
	_cleanup_library()
	var mirror_root: String = OS.get_user_data_dir().path_join("mirror_test_dual_os")
	var tools_dir: String = mirror_root.path_join("tools").path_join("godot").path_join("4.7.2")
	DirAccess.make_dir_recursive_absolute(tools_dir)

	var host_platform: String = MirrorRepositoryScript.get_current_platform_id()
	var host_exe: String = "Godot_v4.7.2-stable_win64.exe" if host_platform == "win64" else "Godot_v4.7.2-stable_linux.x86_64"
	var zip_rel_path: String = "tools/godot/4.7.2/godot_host.zip"
	var zip_abs_path: String = mirror_root.path_join(zip_rel_path)

	var zipper: ZIPPacker = ZIPPacker.new()
	var open_err: Error = zipper.open(zip_abs_path)
	_expect(open_err == OK, "ZIPPacker should create local mirror archive", results)
	zipper.start_file(host_exe)
	zipper.write_file("Mock Local Mirror Godot Binary".to_utf8_buffer())
	zipper.close_file()
	zipper.close()

	var hash_res: Dictionary = CryptoUtils.compute_sha256(zip_abs_path)
	var host_sha: String = String(hash_res.get("sha256", ""))
	var repo_path: String = mirror_root.path_join("repository.json")
	var repo_data: Dictionary = {
		"schema_version": 1,
		"mirror_name": "Air-Gapped Dual-OS Mirror",
		"tools": [
			{
				"id": "godot",
				"version": "4.7.2",
				"platform": "other-unsupported-os",
				"archive_path": "tools/godot/4.7.2/missing_other_os.tar.gz",
				"executable_path": "godot_other",
				"sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
			},
			{
				"id": "godot",
				"version": "4.7.2",
				"platform": host_platform,
				"archive_path": zip_rel_path,
				"executable_path": host_exe,
				"sha256": host_sha
			},
			{
				"id": "blender",
				"version": "5.2",
				"platform": "other-unsupported-os",
				"archive_path": zip_rel_path,
				"executable_path": "blender_other",
				"sha256": host_sha
			}
		]
	}
	var repo_file: FileAccess = FileAccess.open(repo_path, FileAccess.WRITE)
	repo_file.store_string(JSON.stringify(repo_data))
	repo_file.close()

	var hydrator: MirrorHydrator = MirrorHydratorScript.new(mirror_root)
	var result: Dictionary = hydrator.hydrate([{"tool_id": "godot", "version": "4.7.2"}])
	_expect(result["success"] == true, "local mirror hydration should succeed using host platform entry", results)
	_expect(result["installed_count"] == 1, "installed_count should be 1", results)
	_expect(hydrator.library.tool_exists("godot", "4.7.2"), "godot 4.7.2 should exist in central library", results)

	var meta_path: String = hydrator.library.get_tool_path("godot", "4.7.2").path_join("ogs_metadata.json")
	_expect(FileAccess.file_exists(meta_path), "MirrorHydrator should write ogs_metadata.json on install", results)
	if FileAccess.file_exists(meta_path):
		var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(meta_file.get_as_text())
		meta_file.close()
		_expect(typeof(parsed) == TYPE_DICTIONARY and String(parsed.get("executable_path", "")) == host_exe, "ogs_metadata.json should store host executable_path", results)

	var fail_result: Dictionary = hydrator.hydrate([{"tool_id": "blender", "version": "5.2"}])
	_expect(fail_result["success"] == false, "local mirror hydration should reject tool only available for another platform", results)
	_expect(fail_result["failed_count"] == 1, "failed_count should be 1 for non-host tool", results)

	_recursive_remove_dir(mirror_root)
	_cleanup_library()

func _test_legacy_schema_v1_fallback_and_metadata(results: Dictionary) -> void:
	## Legacy mirror entries omitting platform should still hydrate and write ogs_metadata.json.
	_cleanup_library()
	var mirror_root: String = OS.get_user_data_dir().path_join("mirror_test_legacy_v1")
	var tools_dir: String = mirror_root.path_join("tools").path_join("audacity").path_join("3.7.7")
	DirAccess.make_dir_recursive_absolute(tools_dir)

	var zip_rel_path: String = "tools/audacity/3.7.7/audacity.zip"
	var zip_abs_path: String = mirror_root.path_join(zip_rel_path)
	var zipper: ZIPPacker = ZIPPacker.new()
	zipper.open(zip_abs_path)
	zipper.start_file("audacity.exe")
	zipper.write_file("Mock Legacy Binary".to_utf8_buffer())
	zipper.close_file()
	zipper.close()

	var sha: String = String(CryptoUtils.compute_sha256(zip_abs_path).get("sha256", ""))
	var repo_path: String = mirror_root.path_join("repository.json")
	var repo_file: FileAccess = FileAccess.open(repo_path, FileAccess.WRITE)
	repo_file.store_string(JSON.stringify({
		"schema_version": 1,
		"mirror_name": "Legacy Schema v1 Mirror",
		"tools": [
			{
				"id": "audacity",
				"version": "3.7.7",
				"archive_path": zip_rel_path,
				"executable_path": "audacity.exe",
				"sha256": sha
			}
		]
	}))
	repo_file.close()

	var hydrator: MirrorHydrator = MirrorHydratorScript.new(mirror_root)
	var result: Dictionary = hydrator.hydrate([{"tool_id": "audacity", "version": "3.7.7"}])
	_expect(result["success"] == true, "legacy v1 mirror without platform field should still hydrate", results)

	var meta_path: String = hydrator.library.get_tool_path("audacity", "3.7.7").path_join("ogs_metadata.json")
	_expect(FileAccess.file_exists(meta_path), "legacy v1 hydration should also write ogs_metadata.json", results)
	if FileAccess.file_exists(meta_path):
		var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(meta_file.get_as_text())
		meta_file.close()
		_expect(typeof(parsed) == TYPE_DICTIONARY and String(parsed.get("executable_path", "")) == "audacity.exe", "legacy ogs_metadata.json should contain executable_path", results)

	_recursive_remove_dir(mirror_root)
	_cleanup_library()

func _test_staging_preserves_archive_suffixes(results: Dictionary) -> void:
	## MirrorHydrator should preserve .zip, .tar.gz, .tgz, .tar.xz, and .AppImage suffixes when staging archives.
	_cleanup_library()
	var mirror_root: String = OS.get_user_data_dir().path_join("mirror_test_suffixes")
	var archive_dir: String = mirror_root.path_join("tools")
	DirAccess.make_dir_recursive_absolute(archive_dir)

	var host_platform: String = MirrorRepositoryScript.get_current_platform_id()
	var cases: Array[Dictionary] = [
		{"tool_id": "godot", "version": "4.7.2", "rel_path": "tools/godot-4.7.2.zip", "expected_ext": ".zip", "exe": "godot"},
		{"tool_id": "blender", "version": "5.2", "rel_path": "tools/blender-5.2.tar.xz", "expected_ext": ".tar.xz", "exe": "blender"},
		{"tool_id": "krita", "version": "5.3.3", "rel_path": "tools/krita-5.3.3.AppImage", "expected_ext": ".AppImage", "exe": "krita.AppImage"},
		{"tool_id": "audacity", "version": "3.7.8", "rel_path": "tools/audacity-3.7.8.tar.gz", "expected_ext": ".tar.gz", "exe": "audacity"},
		{"tool_id": "git", "version": "2.56.0.4", "rel_path": "tools/git-2.56.0.4.tgz", "expected_ext": ".tgz", "exe": "bin/git"},
	]

	var repo_tools: Array[Dictionary] = []
	var hydrate_requests: Array[Dictionary] = []
	for case_item: Dictionary in cases:
		var rel_path: String = String(case_item["rel_path"])
		var abs_path: String = mirror_root.path_join(rel_path)
		var f: FileAccess = FileAccess.open(abs_path, FileAccess.WRITE)
		f.store_buffer(("mock-mirror-" + String(case_item["tool_id"])).to_utf8_buffer())
		f.close()
		var sha: String = String(CryptoUtils.compute_sha256(abs_path).get("sha256", ""))
		repo_tools.append({
			"id": String(case_item["tool_id"]),
			"version": String(case_item["version"]),
			"platform": host_platform,
			"archive_path": rel_path,
			"executable_path": String(case_item["exe"]),
			"sha256": sha
		})
		hydrate_requests.append({
			"tool_id": String(case_item["tool_id"]),
			"version": String(case_item["version"])
		})

	var repo_path: String = mirror_root.path_join("repository.json")
	var repo_file: FileAccess = FileAccess.open(repo_path, FileAccess.WRITE)
	repo_file.store_string(JSON.stringify({
		"schema_version": 1,
		"mirror_name": "Multi-Extension Local Mirror",
		"tools": repo_tools
	}))
	repo_file.close()

	var hydrator: MirrorHydrator = MirrorHydratorScript.new(mirror_root)
	var spy: SpyMirrorExtractor = SpyMirrorExtractor.new()
	hydrator.extractor = spy
	var result: Dictionary = hydrator.hydrate(hydrate_requests)

	_expect(result["success"] == true, "local mirror hydration should succeed for all multi-extension archives with spy extractor", results)
	_expect(spy.captured_archive_paths.size() == cases.size(), "spy extractor should receive all 5 staged archives", results)
	for i: int in range(mini(cases.size(), spy.captured_archive_paths.size())):
		var expected_ext: String = String(cases[i]["expected_ext"])
		_expect(spy.captured_archive_paths[i].ends_with(expected_ext), "local staged archive should preserve suffix %s (got %s)" % [expected_ext, spy.captured_archive_paths[i]], results)
		_expect(spy.staged_files_existed[i] == true, "local staged archive should exist during extraction", results)
		var meta_path: String = hydrator.library.get_tool_path(String(cases[i]["tool_id"]), String(cases[i]["version"])).path_join("ogs_metadata.json")
		_expect(FileAccess.file_exists(meta_path), "ogs_metadata.json should be written for %s" % String(cases[i]["tool_id"]), results)

	_recursive_remove_dir(mirror_root)
	_cleanup_library()

func _cleanup_library() -> void:
	## Removes test tool directories from the isolated test library.
	var library_root: String = PathResolver.new().get_library_root()
	if not library_root.is_empty() and DirAccess.dir_exists_absolute(library_root):
		for tool_id: String in ["godot", "blender", "krita", "audacity", "git"]:
			var tool_dir: String = library_root.path_join(tool_id)
			if DirAccess.dir_exists_absolute(tool_dir):
				_recursive_remove_dir(tool_dir)

func _recursive_remove_dir(path: String) -> void:
	## Recursively removes a directory and all its contents.
	var dir: DirAccess = DirAccess.open(path)
	if dir != null:
		dir.list_dir_begin()
		var file_name: String = dir.get_next()
		while file_name != "":
			var full_path: String = path.path_join(file_name)
			if dir.current_is_dir():
				_recursive_remove_dir(full_path)
			else:
				DirAccess.remove_absolute(full_path)
			file_name = dir.get_next()
		dir.list_dir_end()
	DirAccess.remove_absolute(path)
