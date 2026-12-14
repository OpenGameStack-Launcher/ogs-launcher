## RemoteMirrorHydratorTests: Unit tests for remote mirror hydration behavior.

extends RefCounted
class_name RemoteMirrorHydratorTests

const RemoteMirrorHydratorScript = preload("res://scripts/mirror/remote_mirror_hydrator.gd")
const BaseHydratorScript = preload("res://scripts/mirror/base_hydrator.gd")
const MirrorRepositoryScript = preload("res://scripts/mirror/mirror_repository.gd")
const OgsConfigScript = preload("res://scripts/config/ogs_config.gd")
const CryptoUtils = preload("res://scripts/utils/crypto_utils.gd")

class SpyRemoteExtractor:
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
	## Runs RemoteMirrorHydrator unit tests.
	var results = {"passed": 0, "failed": 0, "failures": []}
	_cleanup_library()
	await _test_missing_repository_url(results)
	await _test_invalid_repository_json(results)
	await _test_missing_archive_file(results)
	await _test_http_download_loopback_integration(results)
	_test_extract_archive_suffix_parsing(results)
	await _test_platform_entry_selection(results)
	await _test_staging_preserves_multi_extension_suffixes(results)
	_cleanup_library()
	return results

func _expect(condition: bool, message: String, results: Dictionary) -> void:
	## Records test assertions.
	if condition:
		results["passed"] += 1
	else:
		results["failed"] += 1
		results["failures"].append(message)

func _test_missing_repository_url(results: Dictionary) -> void:
	## Hydration should fail when repository_url is missing.
	OfflineEnforcer.reset()
	var hydrator = RemoteMirrorHydratorScript.new("")
	var result = await hydrator.hydrate([
		{"tool_id": "godot", "version": "4.3"}
	])
	_expect(result["success"] == false, "should fail without repository_url", results)

func _test_invalid_repository_json(results: Dictionary) -> void:
	## Hydration should fail when repository.json is invalid.
	OfflineEnforcer.reset()
	var temp_root = OS.get_user_data_dir().path_join("remote_repo_invalid")
	if not DirAccess.dir_exists_absolute(temp_root):
		DirAccess.make_dir_recursive_absolute(temp_root)
	var repo_path = temp_root.path_join("repository.json")
	var file = FileAccess.open(repo_path, FileAccess.WRITE)
	if file:
		file.store_string("not-json")
		file.close()

	var hydrator = RemoteMirrorHydratorScript.new(repo_path)
	var result = await hydrator.hydrate([
		{"tool_id": "godot", "version": "4.3"}
	])
	_expect(result["success"] == false, "should fail on invalid repository json", results)

	if FileAccess.file_exists(repo_path):
		DirAccess.remove_absolute(repo_path)
	if DirAccess.dir_exists_absolute(temp_root):
		DirAccess.remove_absolute(temp_root)

func _test_missing_archive_file(results: Dictionary) -> void:
	## Hydration should fail when archive_url points to a missing local file.
	OfflineEnforcer.reset()
	var temp_root = OS.get_user_data_dir().path_join("remote_repo_missing_archive")
	if not DirAccess.dir_exists_absolute(temp_root):
		DirAccess.make_dir_recursive_absolute(temp_root)
	var repo_path = temp_root.path_join("repository.json")
	var missing_archive = temp_root.path_join("missing_archive.zip")
	var repo_json = {
		"schema_version": 1,
		"mirror_name": "OGS Remote",
		"tools": [
			{
				"id": "godot",
				"version": "4.3",
				"archive_url": missing_archive,
				"sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
			}
		]
	}
	var file = FileAccess.open(repo_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(repo_json))
		file.close()

	var hydrator = RemoteMirrorHydratorScript.new(repo_path)
	var result = await hydrator.hydrate([
		{"tool_id": "godot", "version": "4.3"}
	])
	_expect(result["success"] == false, "should fail when archive file is missing", results)
	_expect(result["failed_count"] == 1, "failed_count should be 1 when archive missing", results)

	if FileAccess.file_exists(repo_path):
		DirAccess.remove_absolute(repo_path)
	if DirAccess.dir_exists_absolute(temp_root):
		DirAccess.remove_absolute(temp_root)

func _test_http_download_loopback_integration(results: Dictionary) -> void:
	## Tests remote HTTP tool download end-to-end using a loopback TCPServer on 127.0.0.1.
	var was_offline: bool = OfflineEnforcer.is_offline()
	var prev_reason: String = OfflineEnforcer.get_reason()
	OfflineEnforcer.reset()

	var temp_root: String = OS.get_user_data_dir().path_join("remote_loopback_test")
	if not DirAccess.dir_exists_absolute(temp_root):
		DirAccess.make_dir_recursive_absolute(temp_root)

	var zip_path: String = temp_root.path_join("godot_test.zip")
	var repo_path: String = temp_root.path_join("repository.json")

	# 1. Create a valid mock zip archive
	var zipper: ZIPPacker = ZIPPacker.new()
	var zip_err: Error = zipper.open(zip_path)
	_expect(zip_err == OK, "ZIPPacker open should succeed", results)
	zipper.start_file("godot.exe")
	zipper.write_file("OGS Mock Godot Executable Payload".to_utf8_buffer())
	zipper.close_file()
	zipper.close()

	var hash_res: Dictionary = CryptoUtils.compute_sha256(zip_path)
	_expect(hash_res["success"] == true, "sha256 computation of test zip should succeed", results)
	var expected_hash: String = hash_res.get("sha256", "")

	var zip_file: FileAccess = FileAccess.open(zip_path, FileAccess.READ)
	_expect(zip_file != null, "test zip file should be openable", results)
	var zip_bytes: PackedByteArray = zip_file.get_buffer(zip_file.get_length())
	zip_file.close()

	# 2. Setup loopback TCPServer on 127.0.0.1 ephemeral port
	var server: TCPServer = TCPServer.new()
	var listen_err: Error = server.listen(0, "127.0.0.1")
	_expect(listen_err == OK, "TCPServer listen should succeed on ephemeral port", results)
	var port: int = server.get_local_port()

	var thread_state: Dictionary = {"running": true}
	var server_thread: Thread = Thread.new()
	var server_worker: Callable = func() -> void:
		while thread_state["running"]:
			if server.is_connection_available():
				var peer: StreamPeerTCP = server.take_connection()
				if peer != null:
					var wait_count: int = 0
					while peer.get_status() == StreamPeerTCP.STATUS_CONNECTED and peer.get_available_bytes() == 0 and wait_count < 100:
						OS.delay_msec(10)
						wait_count += 1
					if peer.get_available_bytes() > 0:
						var _req: PackedByteArray = peer.get_data(peer.get_available_bytes())[1]
						var header: String = "HTTP/1.1 200 OK\r\nContent-Type: application/zip\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % zip_bytes.size()
						peer.put_data(header.to_utf8_buffer())
						peer.put_data(zip_bytes)
						peer.disconnect_from_host()
			OS.delay_msec(10)

	server_thread.start(server_worker)

	# 3. Create repository.json referencing the loopback HTTP archive URL
	var repo_json: Dictionary = {
		"schema_version": 1,
		"mirror_name": "Loopback Test Mirror",
		"tools": [
			{
				"id": "godot",
				"version": "4.3",
				"archive_url": "http://127.0.0.1:%d/godot-4.3.zip" % port,
				"sha256": expected_hash,
				"executable_path": "godot.exe"
			}
		]
	}
	var repo_file: FileAccess = FileAccess.open(repo_path, FileAccess.WRITE)
	if repo_file:
		repo_file.store_string(JSON.stringify(repo_json))
		repo_file.close()

	# 4. Run hydration
	var hydrator = RemoteMirrorHydratorScript.new(repo_path)
	var install_complete_data: Dictionary = {"emitted": false, "tool_id": "", "version": "", "success": false, "error_message": ""}
	hydrator.tool_install_complete.connect(func(tid: String, ver: String, succ: bool, err_msg: String) -> void:
		install_complete_data["emitted"] = true
		install_complete_data["tool_id"] = tid
		install_complete_data["version"] = ver
		install_complete_data["success"] = succ
		install_complete_data["error_message"] = err_msg
	)

	var download_progress_data: Dictionary = {"emitted": false, "downloaded": 0, "total": 0}
	hydrator.tool_download_progress.connect(func(_tid: String, _ver: String, dl: int, tot: int) -> void:
		download_progress_data["emitted"] = true
		download_progress_data["downloaded"] = dl
		download_progress_data["total"] = tot
	)

	var result: Dictionary = await hydrator.hydrate([
		{"tool_id": "godot", "version": "4.3"}
	])

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null:
		await tree.process_frame
		await tree.process_frame

	_expect(result["success"] == true, "hydration should succeed over loopback HTTP", results)
	_expect(result["installed_count"] == 1, "installed_count should be 1", results)
	_expect(result["failed_count"] == 0, "failed_count should be 0", results)
	_expect(install_complete_data["emitted"] == true, "tool_install_complete should be emitted", results)
	_expect(install_complete_data["success"] == true, "tool_install_complete success should be true", results)
	_expect(install_complete_data["tool_id"] == "godot", "tool_install_complete tool_id should be godot", results)
	_expect(hydrator.library.tool_exists("godot", "4.3") == true, "godot 4.3 should be installed in library", results)
	_expect(download_progress_data["emitted"] == true, "tool_download_progress should be emitted during HTTP transfer", results)

	# 5. Clean up server thread and socket
	thread_state["running"] = false
	server_thread.wait_to_finish()
	server.stop()

	# 6. Clean up temporary files
	if FileAccess.file_exists(zip_path):
		DirAccess.remove_absolute(zip_path)
	if FileAccess.file_exists(repo_path):
		DirAccess.remove_absolute(repo_path)
	if DirAccess.dir_exists_absolute(temp_root):
		DirAccess.remove_absolute(temp_root)

	# 7. Restore OfflineEnforcer state
	if was_offline:
		var restore_cfg: OgsConfig = OgsConfigScript.from_dict({
			"offline_mode": prev_reason == "offline_mode",
			"force_offline": prev_reason == "force_offline"
		})
		OfflineEnforcer.apply_config(restore_cfg)
	else:
		OfflineEnforcer.reset()

func _test_extract_archive_suffix_parsing(results: Dictionary) -> void:
	## Verifies shared archive suffix extraction handles multi-part extensions, case, query/fragment, and fallback.
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/tool.zip") == ".zip", "should detect .zip suffix", results)
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/tool.tar.gz") == ".tar.gz", "should detect .tar.gz suffix", results)
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/tool.tgz") == ".tgz", "should detect .tgz suffix", results)
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/tool.tar.xz") == ".tar.xz", "should detect .tar.xz suffix", results)
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/tool.AppImage") == ".AppImage", "should detect .AppImage suffix", results)
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/tool.appimage") == ".AppImage", "should match .appimage case-insensitively", results)
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/tool.TAR.GZ?download=1#hash.zip") == ".tar.gz", "should ignore query strings and fragments", results)
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/tool.tar.xz#top?file=a.zip") == ".tar.xz", "should ignore fragment before query string", results)
	_expect(BaseHydratorScript.extract_archive_suffix("https://example.com/no-extension") == ".zip", "should default safely to .zip for unknown suffixes", results)
	_expect(BaseHydratorScript.extract_archive_suffix("") == ".zip", "should default safely to .zip for empty strings", results)

func _test_platform_entry_selection(results: Dictionary) -> void:
	## Verifies RemoteMirrorHydrator selects the active host platform entry from a dual-OS repository.
	_cleanup_library()
	OfflineEnforcer.reset()
	var temp_root: String = OS.get_user_data_dir().path_join("remote_platform_selection_test")
	if not DirAccess.dir_exists_absolute(temp_root):
		DirAccess.make_dir_recursive_absolute(temp_root)

	var host_zip: String = temp_root.path_join("godot_host.zip")
	var zipper: ZIPPacker = ZIPPacker.new()
	zipper.open(host_zip)
	zipper.start_file("godot_host_bin")
	zipper.write_file("Mock Host Binary".to_utf8_buffer())
	zipper.close_file()
	zipper.close()

	var hash_res: Dictionary = CryptoUtils.compute_sha256(host_zip)
	var host_sha: String = String(hash_res.get("sha256", ""))
	var host_platform: String = MirrorRepositoryScript.get_current_platform_id()
	var host_exe: String = "godot_host.exe" if host_platform == "win64" else "godot_host"

	var repo_path: String = temp_root.path_join("repository.json")
	var repo_json: Dictionary = {
		"schema_version": 1,
		"mirror_name": "Dual-OS Remote",
		"tools": [
			{
				"id": "godot",
				"version": "4.7.2",
				"platform": "other-unsupported-os",
				"archive_url": temp_root.path_join("nonexistent_other_os.tar.gz"),
				"executable_path": "godot_other",
				"sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
			},
			{
				"id": "godot",
				"version": "4.7.2",
				"platform": host_platform,
				"archive_url": host_zip,
				"executable_path": host_exe,
				"sha256": host_sha
			},
			{
				"id": "blender",
				"version": "5.2",
				"platform": "other-unsupported-os",
				"archive_url": host_zip,
				"executable_path": "blender_other",
				"sha256": host_sha
			}
		]
	}
	var repo_file: FileAccess = FileAccess.open(repo_path, FileAccess.WRITE)
	if repo_file != null:
		repo_file.store_string(JSON.stringify(repo_json))
		repo_file.close()

	var hydrator: RemoteMirrorHydrator = RemoteMirrorHydratorScript.new(repo_path)
	var ok_result: Dictionary = await hydrator.hydrate([{"tool_id": "godot", "version": "4.7.2"}])
	_expect(ok_result["success"] == true, "remote hydrator should succeed using host platform entry", results)
	_expect(ok_result["installed_count"] == 1, "remote hydrator should install 1 tool", results)

	var meta_path: String = hydrator.library.get_tool_path("godot", "4.7.2").path_join("ogs_metadata.json")
	_expect(FileAccess.file_exists(meta_path), "remote hydrator should write ogs_metadata.json", results)
	if FileAccess.file_exists(meta_path):
		var meta_file: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(meta_file.get_as_text())
		meta_file.close()
		_expect(typeof(parsed) == TYPE_DICTIONARY and String(parsed.get("executable_path", "")) == host_exe, "ogs_metadata.json should contain host platform executable_path", results)

	var fail_result: Dictionary = await hydrator.hydrate([{"tool_id": "blender", "version": "5.2"}])
	_expect(fail_result["success"] == false, "remote hydrator should fail when tool only exists for another platform", results)
	_expect(fail_result["failed_count"] == 1, "failed_count should be 1 for non-host tool", results)

	_recursive_remove_dir(temp_root)
	_cleanup_library()

func _test_staging_preserves_multi_extension_suffixes(results: Dictionary) -> void:
	## Verifies RemoteMirrorHydrator._stage_archive preserves .zip, .tar.gz, .tgz, .tar.xz, and .AppImage suffixes.
	_cleanup_library()
	OfflineEnforcer.reset()
	var temp_root: String = OS.get_user_data_dir().path_join("remote_suffix_staging_test")
	if not DirAccess.dir_exists_absolute(temp_root):
		DirAccess.make_dir_recursive_absolute(temp_root)

	var cases: Array[Dictionary] = [
		{"tool_id": "godot", "version": "4.7.2", "file": "godot-4.7.2.zip", "url_suffix": ".zip?token=1#frag", "expected_ext": ".zip"},
		{"tool_id": "blender", "version": "5.2", "file": "blender-5.2.tar.xz", "url_suffix": ".tar.xz?v=2", "expected_ext": ".tar.xz"},
		{"tool_id": "krita", "version": "5.3.3", "file": "krita-5.3.3.AppImage", "url_suffix": ".AppImage#dl", "expected_ext": ".AppImage"},
		{"tool_id": "audacity", "version": "3.7.8", "file": "audacity-3.7.8.tar.gz", "url_suffix": ".tar.gz", "expected_ext": ".tar.gz"},
		{"tool_id": "git", "version": "2.56.0.4", "file": "git-2.56.0.4.tgz", "url_suffix": ".tgz", "expected_ext": ".tgz"},
	]

	var payloads: Dictionary = {}
	var expected_hashes: Dictionary = {}
	for case_item: Dictionary in cases:
		var mock_path: String = temp_root.path_join(String(case_item["file"]))
		var f: FileAccess = FileAccess.open(mock_path, FileAccess.WRITE)
		var content: PackedByteArray = ("payload-" + String(case_item["tool_id"])).to_utf8_buffer()
		f.store_buffer(content)
		f.close()
		payloads[String(case_item["tool_id"])] = content
		expected_hashes[String(case_item["tool_id"])] = String(CryptoUtils.compute_sha256(mock_path).get("sha256", ""))

	var server: TCPServer = TCPServer.new()
	var listen_err: Error = server.listen(0, "127.0.0.1")
	_expect(listen_err == OK, "TCPServer listen should succeed for multi-extension staging test", results)
	var port: int = server.get_local_port()

	var thread_state: Dictionary = {"running": true}
	var server_thread: Thread = Thread.new()
	var server_worker: Callable = func() -> void:
		while thread_state["running"]:
			if server.is_connection_available():
				var peer: StreamPeerTCP = server.take_connection()
				if peer != null:
					var wait_count: int = 0
					while peer.get_status() == StreamPeerTCP.STATUS_CONNECTED and peer.get_available_bytes() == 0 and wait_count < 100:
						OS.delay_msec(10)
						wait_count += 1
					if peer.get_available_bytes() > 0:
						var req_bytes: PackedByteArray = peer.get_data(peer.get_available_bytes())[1]
						var req_text: String = req_bytes.get_string_from_utf8()
						var body_bytes: PackedByteArray = PackedByteArray()
						for tid_var: Variant in payloads.keys():
							var tid: String = String(tid_var)
							if req_text.contains("/" + tid):
								body_bytes = payloads[tid]
								break
						var header: String = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % body_bytes.size()
						peer.put_data(header.to_utf8_buffer())
						peer.put_data(body_bytes)
						peer.disconnect_from_host()
			OS.delay_msec(10)
	server_thread.start(server_worker)

	var host_platform: String = MirrorRepositoryScript.get_current_platform_id()
	var repo_tools: Array[Dictionary] = []
	var hydrate_requests: Array[Dictionary] = []
	for case_item: Dictionary in cases:
		var tid: String = String(case_item["tool_id"])
		var ver: String = String(case_item["version"])
		repo_tools.append({
			"id": tid,
			"version": ver,
			"platform": host_platform,
			"archive_url": "http://127.0.0.1:%d/%s%s" % [port, tid, String(case_item["url_suffix"])],
			"sha256": String(expected_hashes[tid]),
			"executable_path": tid + "_bin"
		})
		hydrate_requests.append({"tool_id": tid, "version": ver})

	var repo_path: String = temp_root.path_join("repository.json")
	var repo_file: FileAccess = FileAccess.open(repo_path, FileAccess.WRITE)
	repo_file.store_string(JSON.stringify({
		"schema_version": 1,
		"mirror_name": "Multi-Ext Remote",
		"tools": repo_tools
	}))
	repo_file.close()

	var hydrator: RemoteMirrorHydrator = RemoteMirrorHydratorScript.new(repo_path)
	var spy: SpyRemoteExtractor = SpyRemoteExtractor.new()
	hydrator.extractor = spy
	var result: Dictionary = await hydrator.hydrate(hydrate_requests)

	thread_state["running"] = false
	server_thread.wait_to_finish()
	server.stop()

	_expect(result["success"] == true, "multi-extension remote hydration should succeed with spy extractor", results)
	_expect(spy.captured_archive_paths.size() == cases.size(), "spy extractor should receive all 5 staged archives", results)
	for i: int in range(mini(cases.size(), spy.captured_archive_paths.size())):
		var expected_ext: String = String(cases[i]["expected_ext"])
		_expect(spy.captured_archive_paths[i].ends_with(expected_ext), "staged archive should preserve suffix %s (got %s)" % [expected_ext, spy.captured_archive_paths[i]], results)
		_expect(spy.staged_files_existed[i] == true, "staged archive should exist on disk before extraction", results)

	_recursive_remove_dir(temp_root)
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
	var dir = DirAccess.open(path)
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		while file_name != "":
			var full_path = path.path_join(file_name)
			if dir.current_is_dir():
				_recursive_remove_dir(full_path)
			else:
				DirAccess.remove_absolute(full_path)
			file_name = dir.get_next()
	DirAccess.remove_absolute(path)
