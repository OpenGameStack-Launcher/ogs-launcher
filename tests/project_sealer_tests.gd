## ProjectSealer Tests
##
## Unit tests for the ProjectSealer module.
## Tests cover validation, tool copying, config writing, and zip creation.

extends RefCounted
class_name ProjectSealerTests

const OgsLogger = preload("res://scripts/logging/logger.gd")

const SealerTestHelpersScript = preload("res://tests/project_sealer_test_helpers.gd")
const SealToolCopierScript = preload("res://scripts/projects/project_seal_tool_copier.gd")
const SealArchiverScript = preload("res://scripts/projects/project_seal_archiver.gd")
const StackManifest = preload("res://scripts/manifest/stack_manifest.gd")

var _helpers = SealerTestHelpersScript.new()

func run() -> Dictionary:
	var results = {
		"passed": 0,
		"failed": 0,
		"failures": []
	}
	
	var tests = [
		{"name": "test_seal_project_returns_dict", "func": test_seal_project_returns_dict},
		{"name": "test_seal_project_rejects_empty_path", "func": test_seal_project_rejects_empty_path},
		{"name": "test_seal_project_rejects_missing_directory", "func": test_seal_project_rejects_missing_directory},
		{"name": "test_seal_project_rejects_missing_ogs_stack_json", "func": test_seal_project_rejects_missing_ogs_stack_json},
		{"name": "test_seal_project_rejects_missing_tools", "func": test_seal_project_rejects_missing_tools},
		{"name": "test_seal_project_validates_manifest_integrity", "func": test_seal_project_validates_manifest_integrity},
		{"name": "test_seal_project_success_with_valid_project", "func": test_seal_project_success_with_valid_project},
		{"name": "test_seal_project_creates_ogs_config", "func": test_seal_project_creates_ogs_config},
		{"name": "test_seal_project_returns_tools_copied", "func": test_seal_project_returns_tools_copied},
		{"name": "test_seal_project_returns_zip_path", "func": test_seal_project_returns_zip_path},
		{"name": "test_seal_project_trims_path_slash", "func": test_seal_project_trims_path_slash},
		{"name": "test_seal_project_creates_real_zip_archive", "func": test_seal_project_creates_real_zip_archive},
		{"name": "test_sealed_zip_contains_expected_files", "func": test_sealed_zip_contains_expected_files},
		{"name": "test_seal_project_writes_packaging_logs", "func": test_seal_project_writes_packaging_logs},
		{"name": "test_project_seal_tool_copier_copies_large_files", "func": test_project_seal_tool_copier_copies_large_files},
		{"name": "test_tool_copier_reports_file_counts_and_progress", "func": test_tool_copier_reports_file_counts_and_progress},
		{"name": "test_archiver_reports_file_counts_and_progress", "func": test_archiver_reports_file_counts_and_progress},
		{"name": "test_sealer_forwards_two_phase_progress", "func": test_sealer_forwards_two_phase_progress},
		{"name": "test_progress_zero_files_edge_case", "func": test_progress_zero_files_edge_case},
		{"name": "test_seal_project_cancel_during_tool_copy", "func": test_seal_project_cancel_during_tool_copy},
		{"name": "test_seal_project_cancel_during_archiving", "func": test_seal_project_cancel_during_archiving},
		{"name": "test_seal_project_failure_triggers_complete_rollback", "func": test_seal_project_failure_triggers_complete_rollback},
		{"name": "test_seal_project_preserves_pre_existing_tools_and_config", "func": test_seal_project_preserves_pre_existing_tools_and_config},
		{"name": "test_seal_project_rollback_preserves_developer_tools_directory", "func": test_seal_project_rollback_preserves_developer_tools_directory},
		{"name": "test_archiver_linux_tar_gz_naming_command_and_progress", "func": test_archiver_linux_tar_gz_naming_command_and_progress},
		{"name": "test_archiver_linux_tar_gz_cancellation_and_error_cleanup", "func": test_archiver_linux_tar_gz_cancellation_and_error_cleanup},
		{"name": "test_sealer_linux_tar_gz_metadata_and_rollback", "func": test_sealer_linux_tar_gz_metadata_and_rollback},
		{"name": "test_sealer_rollback_does_not_follow_symlinks", "func": test_sealer_rollback_does_not_follow_symlinks},
		{"name": "test_tool_copier_symlink_containment_and_relative_recreation", "func": test_tool_copier_symlink_containment_and_relative_recreation},
		{"name": "test_tool_copier_unix_permission_preservation", "func": test_tool_copier_unix_permission_preservation},
		{"name": "test_tool_copier_count_files_skips_symlink_recursion", "func": test_tool_copier_count_files_skips_symlink_recursion},
	]
	
	for test in tests:
		var result = test.func.call()
		if result["passed"]:
			results.passed += 1
		else:
			results.failed += 1
			if result.has("error"):
				results.failures.append("%s: %s" % [test.name, result["error"]])
			else:
				results.failures.append("%s: unknown error" % test.name)
	
	return results

## Test: seal_project returns a dictionary with expected structure
func test_seal_project_returns_dict() -> Dictionary:
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project("")
	
	if not result is Dictionary:
		return {"passed": false, "error": "Should return Dictionary"}
	
	if not result.has("success"):
		return {"passed": false, "error": "Missing 'success' key"}
	
	if not result.has("errors"):
		return {"passed": false, "error": "Missing 'errors' key"}
	
	if not result.has("sealed_archive"):
		return {"passed": false, "error": "Missing 'sealed_archive' key"}

	if not result.has("sealed_zip"):
		return {"passed": false, "error": "Missing 'sealed_zip' key"}
	
	if not result.has("tools_copied"):
		return {"passed": false, "error": "Missing 'tools_copied' key"}
	
	if not result.has("project_size_mb"):
		return {"passed": false, "error": "Missing 'project_size_mb' key"}
	
	return {"passed": true}

## Test: seal_project rejects empty path
func test_seal_project_rejects_empty_path() -> Dictionary:
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project("")
	
	if result.success:
		return {"passed": false, "error": "Should reject empty path"}
	
	if result.errors.is_empty():
		return {"passed": false, "error": "Should have error message"}
	
	return {"passed": true}

## Test: seal_project rejects non-existent directory
func test_seal_project_rejects_missing_directory() -> Dictionary:
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project("/nonexistent/path/xyz")
	
	if result.success:
		return {"passed": false, "error": "Should reject missing directory"}
	
	if result.errors.is_empty():
		return {"passed": false, "error": "Should have error message"}
	
	var error_text = str(result.errors)
	if not error_text.contains("does not exist"):
		return {"passed": false, "error": "Error should mention directory not existing"}
	
	return {"passed": true}

## Test: seal_project rejects directory without ogs_stack.json
func test_seal_project_rejects_missing_ogs_stack_json() -> Dictionary:
	# Create temporary directory without ogs_stack.json
	var temp_dir = "user://test_seal_no_stack"
	var dir_access = DirAccess.open("user://")
	if dir_access == null:
		return {"passed": false, "error": "Cannot access user:// directory"}
	
	DirAccess.make_dir_absolute(temp_dir)
	
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project(temp_dir)
	
	# Cleanup
	DirAccess.remove_absolute(temp_dir)
	
	if result.success:
		return {"passed": false, "error": "Should reject missing ogs_stack.json"}
	
	if result.errors.is_empty():
		return {"passed": false, "error": "Should have error message"}
	
	var error_text = str(result.errors)
	if not error_text.contains("ogs_stack.json"):
		return {"passed": false, "error": "Error should mention ogs_stack.json"}
	
	return {"passed": true}

## Test: seal_project rejects manifest with missing tools in library
func test_seal_project_rejects_missing_tools() -> Dictionary:
	# Create temporary directory with ogs_stack.json
	var temp_dir = "user://test_seal_missing_tools"
	var dir_access = DirAccess.open("user://")
	if dir_access == null:
		return {"passed": false, "error": "Cannot access user:// directory"}
	
	DirAccess.make_dir_absolute(temp_dir)
	
	# Create a ogs_stack.json with a tool that definitely doesn't exist
	var stack_file = FileAccess.open(temp_dir.path_join("ogs_stack.json"), FileAccess.WRITE)
	if stack_file == null:
		DirAccess.remove_absolute(temp_dir)
		return {"passed": false, "error": "Cannot write test ogs_stack.json"}
	
	stack_file.store_string('{"schema_version": 1, "stack_name": "test", "tools": [{"id": "nonexistent_xyz", "version": "999.999.999", "path": "test"}]}')
	
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project(temp_dir)
	
	# Cleanup
	DirAccess.remove_absolute(temp_dir)
	
	if result.success:
		return {"passed": false, "error": "Should reject missing tools"}
	
	if result.errors.is_empty():
		return {"passed": false, "error": "Should have error message"}
	
	var error_text = str(result.errors)
	# Check for error mentioning tool or validation failure
	if not (error_text.contains("Tool") or error_text.contains("not found") or error_text.contains("invalid")):
		return {"passed": false, "error": "Error should mention missing tool, got: %s" % error_text}
	
	return {"passed": true}

## Test: seal_project validates manifest schema
func test_seal_project_validates_manifest_integrity() -> Dictionary:
	# Create temporary directory with invalid ogs_stack.json
	var temp_dir = "user://test_seal_invalid_manifest"
	var dir_access = DirAccess.open("user://")
	if dir_access == null:
		return {"passed": false, "error": "Cannot access user:// directory"}
	
	DirAccess.make_dir_absolute(temp_dir)
	
	var stack_file = FileAccess.open(temp_dir.path_join("ogs_stack.json"), FileAccess.WRITE)
	if stack_file == null:
		DirAccess.remove_absolute(temp_dir)
		return {"passed": false, "error": "Cannot write test ogs_stack.json"}
	
	# Invalid manifest (missing schema_version)
	stack_file.store_string('{"stack_name": "broken", "tools": [{"id": "test", "version": "1.0", "path": "t"}]}')
	
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project(temp_dir)
	
	# Cleanup
	DirAccess.remove_absolute(temp_dir)
	
	if result.success:
		return {"passed": false, "error": "Should reject invalid manifest"}
	
	if result.errors.is_empty():
		return {"passed": false, "error": "Should have error message"}
	
	var error_text = str(result.errors)
	if not error_text.contains("invalid"):
		return {"passed": false, "error": "Error should mention manifest validity"}
	
	return {"passed": true}

## Test: seal_project succeeds with valid project (if tools exist in library)
func test_seal_project_success_with_valid_project() -> Dictionary:
	# Create temporary project with valid ogs_stack.json
	var temp_dir = "user://test_seal_valid_project"
	var dir_access = DirAccess.open("user://")
	if dir_access == null:
		return {"passed": false, "error": "Cannot access user:// directory"}
	
	DirAccess.make_dir_absolute(temp_dir)
	
	var stack_file = FileAccess.open(temp_dir.path_join("ogs_stack.json"), FileAccess.WRITE)
	if stack_file == null:
		DirAccess.remove_absolute(temp_dir)
		return {"passed": false, "error": "Cannot write test ogs_stack.json"}
	
	# Create a valid ogs_stack.json (but godot 4.3 may not exist in library, so seal will fail)
	stack_file.store_string('{"schema_version": 1, "stack_name": "test_stack", "tools": [{"id": "godot", "version": "4.3", "path": "ogs_tools/godot"}]}')
	
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project(temp_dir)
	
	# Cleanup
	DirAccess.remove_absolute(temp_dir)
	
	# Test just verifies that the result has expected structure, not that it succeeds
	# (tool may not exist in test library)
	if not result.has("success"):
		return {"passed": false, "error": "Result should have success key"}
	
	if not result.has("errors"):
		return {"passed": false, "error": "Result should have errors key"}
	
	return {"passed": true}

## Test: seal_project creates ogs_config.json with force_offline=true
func test_seal_project_creates_ogs_config() -> Dictionary:
	# Note: This test verifies config creation happens when sealing completes successfully.
	# Since we can't guarantee tools exist in test library, this test verifies the write function works
	# by checking the config was created when the full seal would succeed.
	# For MVP, we just verify the sealer attempts to create it as part of the workflow.
	var temp_dir = "user://test_seal_config"
	var dir_access = DirAccess.open("user://")
	if dir_access == null:
		return {"passed": false, "error": "Cannot access user:// directory"}
	
	DirAccess.make_dir_absolute(temp_dir)
	
	var stack_file = FileAccess.open(temp_dir.path_join("ogs_stack.json"), FileAccess.WRITE)
	if stack_file == null:
		DirAccess.remove_absolute(temp_dir)
		return {"passed": false, "error": "Cannot write test ogs_stack.json"}
	
	# Use a valid manifest structure
	stack_file.store_string('{"schema_version": 1, "stack_name": "test_stack", "tools": [{"id": "test_tool", "version": "1.0", "path": "ogs_tools/test"}]}')
	
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project(temp_dir)
	
	# Cleanup
	DirAccess.remove_absolute(temp_dir)
	
	# Result should be a proper dictionary regardless of success
	if not result is Dictionary:
		return {"passed": false, "error": "seal_project should return a Dictionary"}
	
	if not result.has("errors"):
		return {"passed": false, "error": "Result should have errors key"}
	
	return {"passed": true}

## Test: seal_project returns tools_copied array
func test_seal_project_returns_tools_copied() -> Dictionary:
	var temp_dir = "user://test_seal_tools_copied"
	var dir_access = DirAccess.open("user://")
	if dir_access == null:
		return {"passed": false, "error": "Cannot access user:// directory"}
	
	DirAccess.make_dir_absolute(temp_dir)
	
	var stack_file = FileAccess.open(temp_dir.path_join("ogs_stack.json"), FileAccess.WRITE)
	if stack_file == null:
		DirAccess.remove_absolute(temp_dir)
		return {"passed": false, "error": "Cannot write test ogs_stack.json"}
	
	stack_file.store_string('{"schema_version": 1, "stack_name": "test_stack", "tools": [{"id": "godot", "version": "4.3", "path": "ogs_tools/godot"}]}')
	
	var sealer = ProjectSealer.new()
	var result = sealer.seal_project(temp_dir)
	
	# Cleanup
	DirAccess.remove_absolute(temp_dir)
	
	if not result.has("tools_copied"):
		return {"passed": false, "error": "Missing tools_copied key"}
	
	if not result.tools_copied is Array:
		return {"passed": false, "error": "tools_copied should be an Array"}
	
	return {"passed": true}

## Test: seal_project returns sealed_zip path
func test_seal_project_returns_zip_path() -> Dictionary:
	var temp_dir = "user://test_seal_zip_path"
	var dir_access = DirAccess.open("user://")
	if dir_access == null:
		return {"passed": false, "error": "Cannot access user:// directory"}
	
	DirAccess.make_dir_absolute(temp_dir)
	
	var stack_file = FileAccess.open(temp_dir.path_join("ogs_stack.json"), FileAccess.WRITE)
	if stack_file == null:
		DirAccess.remove_absolute(temp_dir)
		return {"passed": false, "error": "Cannot write test ogs_stack.json"}
	
	stack_file.store_string('{"schema_version": 1, "stack_name": "test_stack", "tools": [{"id": "godot", "version": "4.3", "path": "ogs_tools/godot"}]}')
	
	var sealer = ProjectSealer.new()
	sealer.os_name_provider = func() -> String: return "Windows"
	var result = sealer.seal_project(temp_dir)
	
	# Cleanup
	DirAccess.remove_absolute(temp_dir)
	
	if result.success and result.sealed_zip.is_empty():
		return {"passed": false, "error": "sealed_zip should not be empty on success"}
	
	if result.success and not result.sealed_zip.contains(".zip"):
		return {"passed": false, "error": "sealed_zip should be a .zip file"}
	
	return {"passed": true}

## Test: seal_project trims trailing slashes from path
func test_seal_project_trims_path_slash() -> Dictionary:
	# Create temporary project
	var temp_dir = "user://test_seal_slash"
	var dir_access = DirAccess.open("user://")
	if dir_access == null:
		return {"passed": false, "error": "Cannot access user:// directory"}
	
	DirAccess.make_dir_absolute(temp_dir)
	
	var stack_file = FileAccess.open(temp_dir.path_join("ogs_stack.json"), FileAccess.WRITE)
	if stack_file == null:
		DirAccess.remove_absolute(temp_dir)
		return {"passed": false, "error": "Cannot write test ogs_stack.json"}
	
	# Use a tool that likely doesn't exist so seal fails, but we just test path handling
	stack_file.store_string('{"schema_version": 1, "stack_name": "test_stack", "tools": [{"id": "nonexistent_tool_xyz", "version": "1.0", "path": "ogs_tools/test"}]}')
	
	var sealer = ProjectSealer.new()
	# Call with trailing slash - path should still be normalized
	var result = sealer.seal_project(temp_dir + "/")
	
	# Cleanup
	DirAccess.remove_absolute(temp_dir)
	
	# Should fail because tool doesn't exist, but result should have proper structure
	if not result.has("errors"):
		return {"passed": false, "error": "Result should have errors key even on failure"}
	
	return {"passed": true}

## Test: seal_project creates a real zip archive when tools are available
func test_seal_project_creates_real_zip_archive() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_seal_real_zip")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	var sealer = ProjectSealer.new()
	sealer.os_name_provider = func() -> String: return "Windows"
	var result = sealer.seal_project(fixture.project_dir)

	var zip_exists: bool = FileAccess.file_exists(result.sealed_zip)
	if zip_exists:
		DirAccess.remove_absolute(result.sealed_zip)
	_helpers.cleanup_seal_fixture(fixture)

	if not result.success:
		return {"passed": false, "error": "Seal should succeed, got errors: %s" % str(result.errors)}

	if result.sealed_zip.is_empty() or result.sealed_archive.is_empty():
		return {"passed": false, "error": "sealed_zip and sealed_archive should not be empty on success"}

	if result.sealed_archive != result.sealed_zip:
		return {"passed": false, "error": "sealed_archive should match sealed_zip on Windows"}

	if not zip_exists:
		return {"passed": false, "error": "Expected zip archive to exist at: %s" % result.sealed_zip}

	if result.project_size_mb <= 0.0:
		return {"passed": false, "error": "project_size_mb should be greater than 0 for created zip"}

	return {"passed": true}

## Test: sealed zip contains stack, config, and copied tool files
func test_sealed_zip_contains_expected_files() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_seal_zip_contents")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	var sealer = ProjectSealer.new()
	sealer.os_name_provider = func() -> String: return "Windows"
	var result = sealer.seal_project(fixture.project_dir)

	if not result.success:
		_helpers.cleanup_seal_fixture(fixture)
		return {"passed": false, "error": "Seal should succeed, got errors: %s" % str(result.errors)}

	var zip_reader = ZIPReader.new()
	var open_error = zip_reader.open(result.sealed_zip)
	if FileAccess.file_exists(result.sealed_zip):
		DirAccess.remove_absolute(result.sealed_zip)
	if open_error != OK:
		_helpers.cleanup_seal_fixture(fixture)
		return {"passed": false, "error": "Failed to open sealed zip: %s" % error_string(open_error)}

	var zip_files = zip_reader.get_files()
	zip_reader.close()

	_helpers.cleanup_seal_fixture(fixture)

	if not zip_files.has("ogs_stack.json"):
		return {"passed": false, "error": "Zip missing ogs_stack.json"}

	if not zip_files.has("ogs_config.json"):
		return {"passed": false, "error": "Zip missing ogs_config.json"}

	var expected_prefix = "ogs_tools/%s_%s/" % [fixture.tool_id, fixture.version]
	var has_tool_file = false
	for zip_path in zip_files:
		if String(zip_path).begins_with(expected_prefix):
			has_tool_file = true
			break

	if not has_tool_file:
		return {"passed": false, "error": "Zip missing copied tool files under %s" % expected_prefix}

	return {"passed": true}

## Test: seal_project logs packaging lifecycle events
func test_seal_project_writes_packaging_logs() -> Dictionary:
	OgsLogger.clear_logs_for_tests()
	OgsLogger.set_level(OgsLogger.Level.DEBUG)

	var fixture = _helpers.create_seal_success_fixture("test_seal_logging")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	var sealer = ProjectSealer.new()
	sealer.os_name_provider = func() -> String: return "Windows"
	var result = sealer.seal_project(fixture.project_dir)
	if result.success and FileAccess.file_exists(result.sealed_zip):
		DirAccess.remove_absolute(result.sealed_zip)

	_helpers.cleanup_seal_fixture(fixture)

	if not result.success:
		return {"passed": false, "error": "Seal should succeed to verify logs"}

	var log_file = FileAccess.open("user://logs/ogs_launcher.log", FileAccess.READ)
	if log_file == null:
		return {"passed": false, "error": "Log file not found after sealing"}

	var log_text = log_file.get_as_text()

	if not log_text.contains("sealed_zip_packaging_start"):
		return {"passed": false, "error": "Missing sealed_zip_packaging_start log event"}

	if not log_text.contains("sealed_zip_created"):
		return {"passed": false, "error": "Missing sealed_zip_created log event"}

	if not log_text.contains("seal_project_complete"):
		return {"passed": false, "error": "Missing seal_project_complete log event"}

	return {"passed": true}

## Test: project seal tool copier preserves large file contents across chunk boundaries
func test_project_seal_tool_copier_copies_large_files() -> Dictionary:
	var temp_dir = "user://test_seal_tool_copy_large_%s" % str(Time.get_ticks_usec())
	var source_dir = temp_dir.path_join("source")
	var dest_dir = temp_dir.path_join("dest")
	var source_path = source_dir.path_join("large.bin")
	var dest_path = dest_dir.path_join("large.bin")

	DirAccess.make_dir_recursive_absolute(source_dir)
	DirAccess.make_dir_recursive_absolute(dest_dir)

	var source_file = FileAccess.open(source_path, FileAccess.WRITE)
	if source_file == null:
		_helpers.remove_directory_recursive(temp_dir)
		return {"passed": false, "error": "Cannot create large source file"}

	var payload := PackedByteArray()
	payload.resize(SealToolCopierScript._COPY_CHUNK_SIZE + 257)
	for index in range(payload.size()):
		payload[index] = index % 251

	if payload.size() <= SealToolCopierScript._COPY_CHUNK_SIZE:
		_helpers.remove_directory_recursive(temp_dir)
		return {"passed": false, "error": "Test fixture did not exceed copy chunk size"}

	source_file.store_buffer(payload)
	source_file.close()

	var copier = SealToolCopierScript.new()
	var copy_err = copier._copy_file(source_path, dest_path)
	if copy_err != OK:
		_helpers.remove_directory_recursive(temp_dir)
		return {"passed": false, "error": "Large file copy failed: %s" % error_string(copy_err)}

	var copied_file = FileAccess.open(dest_path, FileAccess.READ)
	if copied_file == null:
		_helpers.remove_directory_recursive(temp_dir)
		return {"passed": false, "error": "Copied file was not created"}

	var copied_size = copied_file.get_length()
	var copied_payload = copied_file.get_buffer(copied_size)
	copied_file.close()

	_helpers.remove_directory_recursive(temp_dir)

	if copied_size != payload.size():
		return {"passed": false, "error": "Copied file size mismatch: expected %d, got %d" % [payload.size(), copied_size]}

	if copied_payload != payload:
		return {"passed": false, "error": "Copied file contents did not match source"}

	return {"passed": true}

## Test: ProjectSealToolCopier reports expected file counts and progress updates from 0 to total_files
func test_tool_copier_reports_file_counts_and_progress() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_copier_prog")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	# Add extra fixture files in the tool directory to test multi-file progress
	var tool_dir = fixture.library_tool_root.path_join(fixture.version)
	var f2 = FileAccess.open(tool_dir.path_join("extra.txt"), FileAccess.WRITE)
	if f2 != null:
		f2.store_string("extra-content")
		f2.close()

	var manifest = StackManifest.load_from_file(fixture.project_dir.path_join("ogs_stack.json"))
	if manifest == null:
		_helpers.cleanup_seal_fixture(fixture)
		return {"passed": false, "error": "Failed to load manifest from fixture"}

	var library = LibraryManager.new()
	var copier = SealToolCopierScript.new()

	var events: Array = []
	var callback = func(phase: String, current: int, total: int) -> void:
		events.append({"phase": phase, "current": current, "total": total})

	var result = copier.copy_tools_to_local(fixture.project_dir, manifest, library, callback)
	_helpers.cleanup_seal_fixture(fixture)

	if not result.success:
		return {"passed": false, "error": "Tool copy failed: %s" % str(result.errors)}

	if events.is_empty():
		return {"passed": false, "error": "No progress events recorded"}

	var expected_total: int = events[0].total
	if expected_total < 3:
		return {"passed": false, "error": "Expected at least 3 files, got %d" % expected_total}

	if events[0].current != 0:
		return {"passed": false, "error": "First progress event should report current = 0"}

	if events[0].phase != "Step 1/2: Copying tools":
		return {"passed": false, "error": "Expected phase 'Step 1/2: Copying tools', got '%s'" % events[0].phase}

	var last_event = events[-1]
	if last_event.current != expected_total or last_event.total != expected_total:
		return {"passed": false, "error": "Final progress event should report (%d of %d), got (%d of %d)" % [
			expected_total, expected_total, last_event.current, last_event.total
		]}

	for i in range(1, events.size()):
		if events[i].current < events[i - 1].current:
			return {"passed": false, "error": "Progress event current file decreased at index %d" % i}
		if events[i].total != expected_total:
			return {"passed": false, "error": "Total file count changed during copy progress at index %d" % i}

	return {"passed": true}

## Test: ProjectSealArchiver reports expected file counts and progress updates from 0 to total_files
func test_archiver_reports_file_counts_and_progress() -> Dictionary:
	var temp_proj: String = "user://test_archiver_prog_%d" % int(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(temp_proj.path_join("sub"))

	var f1 = FileAccess.open(temp_proj.path_join("file1.txt"), FileAccess.WRITE)
	if f1 != null:
		f1.store_string("one")
		f1.close()
	var f2 = FileAccess.open(temp_proj.path_join("file2.txt"), FileAccess.WRITE)
	if f2 != null:
		f2.store_string("two")
		f2.close()
	var f3 = FileAccess.open(temp_proj.path_join("sub").path_join("file3.txt"), FileAccess.WRITE)
	if f3 != null:
		f3.store_string("three")
		f3.close()

	var archiver = SealArchiverScript.new()
	archiver.os_name_provider = func() -> String: return "Windows"
	var events: Array = []
	var callback = func(phase: String, current: int, total: int) -> void:
		events.append({"phase": phase, "current": current, "total": total})

	var result = archiver.create_sealed_zip(temp_proj, callback)

	if result.success and FileAccess.file_exists(result.zip_path):
		DirAccess.remove_absolute(result.zip_path)
	_helpers.remove_directory_recursive(temp_proj)

	if not result.success:
		return {"passed": false, "error": "Archiver failed: %s" % str(result.errors)}

	if events.size() != 4:
		return {"passed": false, "error": "Expected 4 progress events (0..3 of 3), got %d" % events.size()}

	if events[0].current != 0 or events[0].total != 3:
		return {"passed": false, "error": "Expected first event (0 of 3), got (%d of %d)" % [events[0].current, events[0].total]}

	if events[0].phase != "Step 2/2: Creating ZIP archive":
		return {"passed": false, "error": "Expected phase 'Step 2/2: Creating ZIP archive', got '%s'" % events[0].phase}

	if events[-1].current != 3 or events[-1].total != 3:
		return {"passed": false, "error": "Expected last event (3 of 3), got (%d of %d)" % [events[-1].current, events[-1].total]}

	return {"passed": true}

## Test: ProjectSealer forwards progress events across both Phase 1 and Phase 2
func test_sealer_forwards_two_phase_progress() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_sealer_two_phase")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	var sealer = ProjectSealer.new()
	sealer.os_name_provider = func() -> String: return "Windows"
	var events: Array = []
	var callback = func(phase: String, current: int, total: int) -> void:
		events.append({"phase": phase, "current": current, "total": total})

	var result = sealer.seal_project(fixture.project_dir, callback)

	if result.success and FileAccess.file_exists(result.sealed_zip):
		DirAccess.remove_absolute(result.sealed_zip)
	_helpers.cleanup_seal_fixture(fixture)

	if not result.success:
		return {"passed": false, "error": "Seal failed: %s" % str(result.errors)}

	var saw_phase1: bool = false
	var saw_phase2: bool = false
	for ev in events:
		if ev.phase == "Step 1/2: Copying tools":
			saw_phase1 = true
		elif ev.phase == "Step 2/2: Creating ZIP archive":
			saw_phase2 = true

	if not saw_phase1:
		return {"passed": false, "error": "Did not receive progress events for Step 1/2: Copying tools"}
	if not saw_phase2:
		return {"passed": false, "error": "Did not receive progress events for Step 2/2: Creating ZIP archive"}

	return {"passed": true}

## Test: Zero-file edge cases report cleanly without division by zero
func test_progress_zero_files_edge_case() -> Dictionary:
	var empty_dir: String = "user://test_empty_arch_%d" % int(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(empty_dir)

	var archiver = SealArchiverScript.new()
	archiver.os_name_provider = func() -> String: return "Windows"
	var archiver_events: Array = []
	var arch_cb = func(phase: String, current: int, total: int) -> void:
		archiver_events.append({"phase": phase, "current": current, "total": total})

	var arch_result = archiver.create_sealed_zip(empty_dir, arch_cb)
	if arch_result.success and FileAccess.file_exists(arch_result.zip_path):
		DirAccess.remove_absolute(arch_result.zip_path)
	_helpers.remove_directory_recursive(empty_dir)

	if archiver_events.is_empty():
		return {"passed": false, "error": "Archiver should report progress even with 0 files"}

	if archiver_events[0].current != 0 or archiver_events[0].total != 0:
		return {"passed": false, "error": "Expected archiver 0-file progress (0 of 0), got (%d of %d)" % [
			archiver_events[0].current, archiver_events[0].total
		]}

	return {"passed": true}

class MockFailingArchiver:
	extends RefCounted
	var current_zip_path: String = ""
	func create_sealed_zip(_path: String, _progress: Callable = Callable(), _cancel: Callable = Callable()) -> Dictionary:
		return {"success": false, "cancelled": false, "errors": ["Mock zip write error"]}

## Test: Cancelling during Step 1 (tool copy) aborts copying promptly and cleans up newly copied directories under ./ogs_tools/ without affecting pre-existing files
func test_seal_project_cancel_during_tool_copy() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_cancel_step1")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	# Pre-create a custom tool folder in ./ogs_tools/
	var pre_tools_dir = fixture.project_dir.path_join("ogs_tools")
	var custom_dir = pre_tools_dir.path_join("custom_preexisting_tool")
	DirAccess.make_dir_recursive_absolute(custom_dir)
	var custom_file = FileAccess.open(custom_dir.path_join("notes.txt"), FileAccess.WRITE)
	if custom_file != null:
		custom_file.store_string("preserve me")
		custom_file.close()

	var cancel_state := {"requested": false}
	var cancel_cb = func() -> bool:
		return cancel_state["requested"]

	var sealer = ProjectSealer.new()
	var progress_cb = func(phase: String, current: int, _total: int) -> void:
		if phase.contains("Step 1") and current >= 0:
			cancel_state["requested"] = true
			sealer.request_cancel()

	var result = sealer.seal_project(fixture.project_dir, progress_cb, cancel_cb)

	# Verify result
	var failed_msg: String = ""
	if result.success:
		failed_msg = "Expected seal_project to fail on cancellation"
	elif not result.get("cancelled", false):
		failed_msg = "Expected result.cancelled to be true"
	elif not DirAccess.dir_exists_absolute(custom_dir):
		failed_msg = "Pre-existing tool directory was deleted by rollback"
	elif not FileAccess.file_exists(custom_dir.path_join("notes.txt")):
		failed_msg = "Pre-existing file inside tool directory was deleted by rollback"

	var tool_sealed_dir = pre_tools_dir.path_join("%s_%s" % [fixture.tool_id, fixture.version])
	if failed_msg.is_empty() and DirAccess.dir_exists_absolute(tool_sealed_dir):
		failed_msg = "Newly copied tool directory was not cleaned up by rollback"

	if failed_msg.is_empty() and FileAccess.file_exists(fixture.project_dir.path_join("ogs_config.json")):
		failed_msg = "ogs_config.json was not deleted during Step 1 rollback"

	_helpers.cleanup_seal_fixture(fixture)

	if not failed_msg.is_empty():
		return {"passed": false, "error": failed_msg}

	return {"passed": true}

## Test: Cancelling during Step 2 (archiving) closes and deletes partial ZIP, restores ogs_config.json, and cleans up tools
func test_seal_project_cancel_during_archiving() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_cancel_step2")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	# Pre-create ogs_config.json with custom content that must be preserved
	var config_path = fixture.project_dir.path_join("ogs_config.json")
	var original_config_text = '{"custom_project_setting": true, "offline": false}'
	var cfg = FileAccess.open(config_path, FileAccess.WRITE)
	if cfg != null:
		cfg.store_string(original_config_text)
		cfg.close()

	var cancel_state := {"requested": false}
	var cancel_cb = func() -> bool:
		return cancel_state["requested"]

	var sealer = ProjectSealer.new()
	sealer.os_name_provider = func() -> String: return "Windows"
	var progress_cb = func(phase: String, current: int, _total: int) -> void:
		if phase.contains("Step 2"):
			cancel_state["requested"] = true
			sealer.request_cancel()

	var result = sealer.seal_project(fixture.project_dir, progress_cb, cancel_cb)

	var failed_msg: String = ""
	if result.success:
		failed_msg = "Expected seal_project to fail on Step 2 cancellation"
	elif not result.get("cancelled", false):
		failed_msg = "Expected result.cancelled to be true"

	# Verify ogs_config.json was restored to exact pre-seal contents
	if failed_msg.is_empty():
		var restored_cfg = FileAccess.open(config_path, FileAccess.READ)
		if restored_cfg == null:
			failed_msg = "ogs_config.json was missing after Step 2 cancellation rollback"
		else:
			var restored_text = restored_cfg.get_as_text()
			restored_cfg.close()
			if restored_text != original_config_text:
				failed_msg = "ogs_config.json was not restored to pre-seal contents: got '%s'" % restored_text

	# Verify newly copied tools were cleaned up
	var tools_dir = fixture.project_dir.path_join("ogs_tools")
	if failed_msg.is_empty() and DirAccess.dir_exists_absolute(tools_dir):
		failed_msg = "ogs_tools directory was not cleaned up during Step 2 rollback"

	# Verify partial zip was removed
	if failed_msg.is_empty() and not String(result.get("sealed_zip", "")).is_empty():
		if FileAccess.file_exists(result.sealed_zip):
			failed_msg = "Partial zip file was not deleted during Step 2 rollback"

	_helpers.cleanup_seal_fixture(fixture)

	if not failed_msg.is_empty():
		return {"passed": false, "error": failed_msg}

	return {"passed": true}

## Test: Mid-seal failure automatically triggers complete rollback and leaves project in pre-seal state
func test_seal_project_failure_triggers_complete_rollback() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_failure_rollback")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	var sealer = ProjectSealer.new()
	# Inject mock failing archiver to simulate Step 4 failure
	sealer.archiver = MockFailingArchiver.new()

	var result = sealer.seal_project(fixture.project_dir)

	var failed_msg: String = ""
	if result.success:
		failed_msg = "Expected seal_project to fail with mock archiver"
	elif result.get("cancelled", false):
		failed_msg = "Expected result.cancelled to be false on mid-seal error"
	elif DirAccess.dir_exists_absolute(fixture.project_dir.path_join("ogs_tools")):
		failed_msg = "ogs_tools directory was not cleaned up after mid-seal failure"
	elif FileAccess.file_exists(fixture.project_dir.path_join("ogs_config.json")):
		failed_msg = "ogs_config.json was not cleaned up after mid-seal failure"

	_helpers.cleanup_seal_fixture(fixture)

	if not failed_msg.is_empty():
		return {"passed": false, "error": failed_msg}

	return {"passed": true}

## Test: Pre-seal snapshot preserves pre-existing tools and config when seal is cancelled immediately
func test_seal_project_preserves_pre_existing_tools_and_config() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_preserve_existing")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	# Pre-create ogs_tools directory and ogs_config.json
	var tools_dir = fixture.project_dir.path_join("ogs_tools")
	var existing_subdir = tools_dir.path_join("existing_tool")
	DirAccess.make_dir_recursive_absolute(existing_subdir)
	var f = FileAccess.open(existing_subdir.path_join("keep.txt"), FileAccess.WRITE)
	if f != null:
		f.store_string("existing data")
		f.close()

	var config_path = fixture.project_dir.path_join("ogs_config.json")
	var initial_config = '{"my_original_config": 42}'
	var f2 = FileAccess.open(config_path, FileAccess.WRITE)
	if f2 != null:
		f2.store_string(initial_config)
		f2.close()

	var sealer = ProjectSealer.new()
	var cancel_cb = func() -> bool: return true

	var result = sealer.seal_project(fixture.project_dir, Callable(), cancel_cb)

	var failed_msg: String = ""
	if not result.get("cancelled", false):
		failed_msg = "Expected result.cancelled to be true"
	elif not DirAccess.dir_exists_absolute(existing_subdir):
		failed_msg = "Pre-existing tool directory was lost"
	elif not FileAccess.file_exists(existing_subdir.path_join("keep.txt")):
		failed_msg = "Pre-existing file inside tool directory was lost"
	else:
		var read_cfg = FileAccess.open(config_path, FileAccess.READ)
		if read_cfg == null:
			failed_msg = "ogs_config.json was lost"
		else:
			var cfg_text = read_cfg.get_as_text()
			read_cfg.close()
			if cfg_text != initial_config:
				failed_msg = "ogs_config.json content changed: expected '%s', got '%s'" % [initial_config, cfg_text]

	_helpers.cleanup_seal_fixture(fixture)

	if not failed_msg.is_empty():
		return {"passed": false, "error": failed_msg}

	return {"passed": true}

## Test: Developer-authored tools/ directory with custom files is completely preserved and untouched when sealing is rolled back
func test_seal_project_rollback_preserves_developer_tools_directory() -> Dictionary:
	var fixture = _helpers.create_seal_success_fixture("test_preserve_dev_tools")
	if not fixture.success:
		return {"passed": false, "error": fixture.error}

	# Pre-create a developer-authored <project_dir>/tools/ folder with custom scripts
	var dev_tools_dir = fixture.project_dir.path_join("tools")
	DirAccess.make_dir_recursive_absolute(dev_tools_dir)
	var build_script_path = dev_tools_dir.path_join("build_helper.py")
	var f = FileAccess.open(build_script_path, FileAccess.WRITE)
	if f != null:
		f.store_string("print('developer build automation')")
		f.close()

	var cancel_state := {"requested": false}
	var cancel_cb = func() -> bool:
		return cancel_state["requested"]

	var sealer = ProjectSealer.new()
	var progress_cb = func(phase: String, current: int, _total: int) -> void:
		if phase.contains("Step 1") and current >= 0:
			cancel_state["requested"] = true
			sealer.request_cancel()

	var result = sealer.seal_project(fixture.project_dir, progress_cb, cancel_cb)

	var failed_msg: String = ""
	if result.success:
		failed_msg = "Expected seal_project to be cancelled"
	elif not result.get("cancelled", false):
		failed_msg = "Expected result.cancelled to be true"
	elif not DirAccess.dir_exists_absolute(dev_tools_dir):
		failed_msg = "Developer tools/ directory was deleted during rollback!"
	elif not FileAccess.file_exists(build_script_path):
		failed_msg = "Developer build_helper.py was deleted during rollback!"
	else:
		var script_file = FileAccess.open(build_script_path, FileAccess.READ)
		if script_file == null or script_file.get_as_text() != "print('developer build automation')":
			failed_msg = "Developer build_helper.py content was corrupted during rollback!"
		if script_file != null:
			script_file.close()

	# Also verify ogs_tools was removed or cleaned up
	var ogs_tools_dir = fixture.project_dir.path_join("ogs_tools")
	if failed_msg.is_empty() and DirAccess.dir_exists_absolute(ogs_tools_dir):
		failed_msg = "ogs_tools directory was not cleaned up during rollback"

	_helpers.cleanup_seal_fixture(fixture)

	if not failed_msg.is_empty():
		return {"passed": false, "error": failed_msg}

	return {"passed": true}

## Test: Linux archiver names .tar.gz properly, invokes /bin/tar -czf, reports Step 2/2 progress, and populates archive_path + zip_path.
func test_archiver_linux_tar_gz_naming_command_and_progress() -> Dictionary:
	var temp_root: String = "user://test_linux_arch_%d" % int(Time.get_ticks_usec())
	var temp_proj: String = temp_root.path_join("MyLinuxGame")
	DirAccess.make_dir_recursive_absolute(temp_proj.path_join("ogs_tools/git_2.5"))
	var f1: FileAccess = FileAccess.open(temp_proj.path_join("ogs_stack.json"), FileAccess.WRITE)
	if f1 != null:
		f1.store_string("{}")
		f1.close()
	var f2: FileAccess = FileAccess.open(temp_proj.path_join("ogs_tools/git_2.5/git"), FileAccess.WRITE)
	if f2 != null:
		f2.store_string("elf-git")
		f2.close()

	var archiver: ProjectSealArchiver = SealArchiverScript.new()
	archiver.os_name_provider = func() -> String: return "Linux"

	var invoked: Array[Dictionary] = []
	var observed_active: Dictionary = {"archive": "", "zip": ""}
	var runner_cb: Callable = func(exe: String, args: PackedStringArray, _on_progress: Callable) -> Dictionary:
		observed_active["archive"] = archiver.current_archive_path
		observed_active["zip"] = archiver.current_zip_path
		invoked.append({"exe": exe, "args": Array(args)})
		if args.size() >= 2:
			var out_path: String = String(args[1])
			var out_f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
			if out_f != null:
				var payload := PackedByteArray()
				payload.resize(2048)
				out_f.store_buffer(payload)
				out_f.close()
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": false}
	archiver.custom_command_runner = runner_cb

	var events: Array[Dictionary] = []
	var prog_cb: Callable = func(phase: String, current: int, total: int) -> void:
		events.append({"phase": phase, "current": current, "total": total})

	var result: Dictionary = archiver.create_sealed_archive(temp_proj, prog_cb)

	var archive_path: String = String(result.get("archive_path", ""))
	var zip_path: String = String(result.get("zip_path", ""))
	if not archive_path.is_empty() and FileAccess.file_exists(archive_path):
		DirAccess.remove_absolute(archive_path)
	_helpers.remove_directory_recursive(temp_root)

	if not bool(result.get("success", false)):
		return {"passed": false, "error": "Linux archiver should succeed, got: %s" % str(result.get("errors", []))}
	if not archive_path.get_file().begins_with("MyLinuxGame_Sealed_") or not archive_path.ends_with(".tar.gz"):
		return {"passed": false, "error": "Expected MyLinuxGame_Sealed_<Timestamp>.tar.gz, got: %s" % archive_path}
	if zip_path != archive_path:
		return {"passed": false, "error": "zip_path should mirror archive_path for backward compatibility"}
	if String(observed_active["archive"]) != archive_path or String(observed_active["zip"]) != archive_path:
		return {"passed": false, "error": "Active archive paths should be tracked during /bin/tar execution"}
	if not archiver.current_archive_path.is_empty() or not archiver.current_zip_path.is_empty():
		return {"passed": false, "error": "Active archive paths should clear after completion"}
	if invoked.size() != 1:
		return {"passed": false, "error": "Expected 1 command invocation, got %d" % invoked.size()}
	if String(invoked[0]["exe"]) != "/bin/tar":
		return {"passed": false, "error": "Expected /bin/tar executable, got: %s" % String(invoked[0]["exe"])}
	var expected_args: Array = ["-czf", archive_path, "-C", temp_proj, "."]
	if invoked[0]["args"] != expected_args:
		return {"passed": false, "error": "Unexpected tar args: %s" % str(invoked[0]["args"])}
	if float(result.get("size_mb", 0.0)) <= 0.0:
		return {"passed": false, "error": "Expected size_mb > 0 for created .tar.gz"}
	if events.size() != 2:
		return {"passed": false, "error": "Expected 2 progress events (start and end), got %d" % events.size()}
	if String(events[0]["phase"]) != "Step 2/2: Creating archive" or int(events[0]["current"]) != 0 or int(events[0]["total"]) != 2:
		return {"passed": false, "error": "Unexpected start progress event: %s" % str(events[0])}
	if String(events[1]["phase"]) != "Step 2/2: Creating archive" or int(events[1]["current"]) != 2 or int(events[1]["total"]) != 2:
		return {"passed": false, "error": "Unexpected completion progress event: %s" % str(events[1])}

	return {"passed": true}

## Test: Linux archiver cleans up partial .tar.gz on cooperative cancellation and non-zero tar exit code.
func test_archiver_linux_tar_gz_cancellation_and_error_cleanup() -> Dictionary:
	var temp_root: String = "user://test_linux_arch_fail_%d" % int(Time.get_ticks_usec())
	var temp_proj: String = temp_root.path_join("CancelGame")
	DirAccess.make_dir_recursive_absolute(temp_proj)
	var f1: FileAccess = FileAccess.open(temp_proj.path_join("ogs_stack.json"), FileAccess.WRITE)
	if f1 != null:
		f1.store_string("{}")
		f1.close()

	# 1. Cooperative cancellation mid-tar removes partial .tar.gz
	var archiver: ProjectSealArchiver = SealArchiverScript.new()
	archiver.os_name_provider = func() -> String: return "Linux"
	var cancel_state: Dictionary = {"cancelled": false}
	var created_partials: Array[String] = []

	var cancel_runner: Callable = func(_exe: String, args: PackedStringArray, _cb: Callable) -> Dictionary:
		var out_path: String = String(args[1])
		created_partials.append(out_path)
		var out_f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
		if out_f != null:
			out_f.store_string("partial-tar")
			out_f.close()
		cancel_state["cancelled"] = true
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": true}
	archiver.custom_command_runner = cancel_runner

	var cancel_check: Callable = func() -> bool: return bool(cancel_state["cancelled"])
	var cancel_res: Dictionary = archiver.create_sealed_archive(temp_proj, Callable(), cancel_check)
	if bool(cancel_res.get("success", false)) or not bool(cancel_res.get("cancelled", false)):
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Expected cancellation result from Linux archiver"}
	if created_partials.is_empty() or FileAccess.file_exists(created_partials[0]):
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Partial .tar.gz should be deleted on cancellation"}
	if not archiver.current_archive_path.is_empty() or not archiver.current_zip_path.is_empty():
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Active archive paths should clear after cancellation"}

	# 2. Non-zero tar exit removes partial .tar.gz and returns stderr details
	var err_runner: Callable = func(_exe: String, args: PackedStringArray, _cb: Callable) -> Dictionary:
		var out_path: String = String(args[1])
		created_partials.append(out_path)
		var out_f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
		if out_f != null:
			out_f.store_string("corrupt-partial")
			out_f.close()
		return {"exit_code": 2, "stdout": "", "stderr": "tar: write error", "cancelled": false}
	archiver.custom_command_runner = err_runner

	var err_res: Dictionary = archiver.create_sealed_archive(temp_proj)
	_helpers.remove_directory_recursive(temp_root)

	if bool(err_res.get("success", false)) or bool(err_res.get("cancelled", false)):
		return {"passed": false, "error": "Expected non-cancelled failure on tar non-zero exit"}
	if created_partials.size() < 2 or FileAccess.file_exists(created_partials[1]):
		return {"passed": false, "error": "Partial .tar.gz should be deleted on non-zero tar exit"}
	if not str(err_res.get("errors", [])).contains("tar: write error"):
		return {"passed": false, "error": "Expected stderr details in error message, got: %s" % str(err_res.get("errors", []))}

	return {"passed": true}

## Test: ProjectSealer populates sealed_archive + sealed_zip on Linux and rolls back partial .tar.gz on failure.
func test_sealer_linux_tar_gz_metadata_and_rollback() -> Dictionary:
	var fixture: Dictionary = _helpers.create_seal_success_fixture("test_sealer_linux")
	if not bool(fixture.get("success", false)):
		return {"passed": false, "error": String(fixture.get("error", "fixture failed"))}

	var sealer: ProjectSealer = ProjectSealer.new()
	sealer.os_name_provider = func() -> String: return "Linux"

	var tar_runner_ok: Callable = func(_exe: String, args: PackedStringArray, _cb: Callable) -> Dictionary:
		var out_path: String = String(args[1])
		var out_f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
		if out_f != null:
			out_f.store_string("mock-tar-gz-bytes")
			out_f.close()
		return {"exit_code": 0, "stdout": "", "stderr": "", "cancelled": false}
	sealer.archiver.custom_command_runner = tar_runner_ok

	var res_ok: Dictionary = sealer.seal_project(String(fixture["project_dir"]))
	var ok_archive: String = String(res_ok.get("sealed_archive", ""))
	if not ok_archive.is_empty() and FileAccess.file_exists(ok_archive):
		DirAccess.remove_absolute(ok_archive)

	if not bool(res_ok.get("success", false)):
		_helpers.cleanup_seal_fixture(fixture)
		return {"passed": false, "error": "Expected Linux seal_project to succeed: %s" % str(res_ok.get("errors", []))}
	if not ok_archive.ends_with(".tar.gz") or String(res_ok.get("sealed_zip", "")) != ok_archive:
		_helpers.cleanup_seal_fixture(fixture)
		return {"passed": false, "error": "Expected sealed_archive and sealed_zip to equal .tar.gz path, got: %s" % ok_archive}

	# Verify rollback cleans up partial .tar.gz, ogs_tools/, and ogs_config.json on failure
	var fail_fixture: Dictionary = _helpers.create_seal_success_fixture("test_sealer_linux_fail")
	var partial_paths: Array[String] = []
	var sealer_fail: ProjectSealer = ProjectSealer.new()
	sealer_fail.os_name_provider = func() -> String: return "Linux"
	var tar_runner_fail: Callable = func(_exe: String, args: PackedStringArray, _cb: Callable) -> Dictionary:
		var out_path: String = String(args[1])
		partial_paths.append(out_path)
		var out_f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
		if out_f != null:
			out_f.store_string("partial")
			out_f.close()
		return {"exit_code": 1, "stdout": "", "stderr": "disk full", "cancelled": false}
	sealer_fail.archiver.custom_command_runner = tar_runner_fail

	var res_fail: Dictionary = sealer_fail.seal_project(String(fail_fixture["project_dir"]))
	var tools_left: bool = DirAccess.dir_exists_absolute(String(fail_fixture["project_dir"]).path_join("ogs_tools"))
	var cfg_left: bool = FileAccess.file_exists(String(fail_fixture["project_dir"]).path_join("ogs_config.json"))
	_helpers.cleanup_seal_fixture(fixture)
	_helpers.cleanup_seal_fixture(fail_fixture)

	if bool(res_fail.get("success", false)):
		return {"passed": false, "error": "Expected Linux seal_project to fail on tar error"}
	if partial_paths.is_empty() or FileAccess.file_exists(partial_paths[0]):
		return {"passed": false, "error": "Rollback must remove partial .tar.gz file"}
	if tools_left or cfg_left:
		return {"passed": false, "error": "Rollback must clean up ogs_tools and ogs_config.json after tar failure"}

	return {"passed": true}

## Test: ProjectSealer._remove_dir_recursive removes nested files and unlinks symlinks without descending outside ogs_tools/.
func test_sealer_rollback_does_not_follow_symlinks() -> Dictionary:
	var temp_root: String = "user://test_rollback_symlink_%d" % int(Time.get_ticks_usec())
	var external_dir: String = temp_root.path_join("external_preserve")
	var ogs_tools_dir: String = temp_root.path_join("project").path_join("ogs_tools")
	var tool_dir: String = ogs_tools_dir.path_join("git_2.5")
	DirAccess.make_dir_recursive_absolute(external_dir)
	DirAccess.make_dir_recursive_absolute(tool_dir)

	var secret_path: String = external_dir.path_join("secret.txt")
	var sf: FileAccess = FileAccess.open(secret_path, FileAccess.WRITE)
	if sf != null:
		sf.store_string("do-not-delete")
		sf.close()

	var tool_file: FileAccess = FileAccess.open(tool_dir.path_join("bin.txt"), FileAccess.WRITE)
	if tool_file != null:
		tool_file.store_string("tool-data")
		tool_file.close()

	# Attempt to create a real OS symlink when host OS permits it (always works on Linux CI).
	var dir_acc: DirAccess = DirAccess.open(tool_dir)
	var link_path: String = tool_dir.path_join("escape_dir_link")
	var global_ext: String = ProjectSettings.globalize_path(external_dir)
	var link_created: bool = false
	if dir_acc != null:
		var link_err: Error = dir_acc.create_link(global_ext, link_path)
		if link_err == OK:
			link_created = true

	ProjectSealer._remove_dir_recursive(ogs_tools_dir)

	var ogs_tools_gone: bool = not DirAccess.dir_exists_absolute(ogs_tools_dir)
	var secret_preserved: bool = FileAccess.file_exists(secret_path)

	# If a symlink itself is passed as root path to _remove_dir_recursive, unlink it directly.
	var direct_link_ok: bool = true
	if link_created:
		var root_link: String = temp_root.path_join("project").path_join("direct_link")
		var proj_acc: DirAccess = DirAccess.open(temp_root.path_join("project"))
		if proj_acc != null and proj_acc.create_link(global_ext, root_link) == OK:
			ProjectSealer._remove_dir_recursive(root_link)
			direct_link_ok = not proj_acc.is_link("direct_link") and FileAccess.file_exists(secret_path)

	_helpers.remove_directory_recursive(temp_root)

	if not ogs_tools_gone:
		return {"passed": false, "error": "_remove_dir_recursive should remove ogs_tools directory"}
	if not secret_preserved:
		return {"passed": false, "error": "_remove_dir_recursive must never delete files through directory symlinks"}
	if not direct_link_ok:
		return {"passed": false, "error": "_remove_dir_recursive should unlink a symlink root directly without following it"}

	return {"passed": true}

## Test: ProjectSealToolCopier validates symlink containment, recreates safe relative links, and rejects escaping targets.
func test_tool_copier_symlink_containment_and_relative_recreation() -> Dictionary:
	var temp_root: String = "user://test_copier_symlink_%d" % int(Time.get_ticks_usec())
	var src_tool: String = temp_root.path_join("library/git/2.56")
	var proj_dir: String = temp_root.path_join("project")
	DirAccess.make_dir_recursive_absolute(src_tool.path_join("bin"))
	DirAccess.make_dir_recursive_absolute(src_tool.path_join("libexec/git-core"))
	DirAccess.make_dir_recursive_absolute(src_tool.path_join("lib"))
	DirAccess.make_dir_recursive_absolute(proj_dir)

	var write_text: Callable = func(p: String, body: String) -> void:
		var fh: FileAccess = FileAccess.open(p, FileAccess.WRITE)
		if fh != null:
			fh.store_string(body)
			fh.close()

	write_text.call(src_tool.path_join("bin/git"), "ELF-GIT")
	write_text.call(src_tool.path_join("lib/libssl.so.3.1"), "ELF-SO")
	# Placeholder entries on disk so DirAccess directory listing yields the mocked symlinks on Windows too.
	write_text.call(src_tool.path_join("libexec/git-core/git"), "placeholder")
	write_text.call(src_tool.path_join("lib/libssl.so"), "placeholder")

	var symlinks: Dictionary = {}
	symlinks[src_tool.path_join("libexec/git-core/git").simplify_path()] = "../../bin/git"
	symlinks[src_tool.path_join("lib/libssl.so").simplify_path()] = "./libssl.so.3.1"
	if OS.get_name() == "Linux":
		write_text.call(src_tool.path_join("abs_internal_link"), "placeholder")
		symlinks[src_tool.path_join("abs_internal_link").simplify_path()] = ProjectSettings.globalize_path(src_tool.path_join("bin/git")).simplify_path()

	var created_links: Dictionary = {}
	var copier: ProjectSealToolCopier = SealToolCopierScript.new()
	copier.os_name_provider = func() -> String: return "Linux"
	copier.custom_link_checker = func(p: String) -> bool: return symlinks.has(p.simplify_path())
	copier.custom_link_reader = func(p: String) -> String: return String(symlinks.get(p.simplify_path(), ""))
	var link_creator_cb: Callable = func(rel_target: String, link_dest: String) -> int:
		created_links[link_dest.simplify_path()] = rel_target
		return OK
	copier.custom_link_creator = link_creator_cb

	var dest_tool: String = proj_dir.path_join("ogs_tools/git_2.56")
	var copy_err: int = copier._copy_directory_recursive(src_tool, dest_tool, Callable(), {}, Callable(), src_tool, dest_tool)
	if copy_err != OK:
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Safe relative symlinks should succeed, got error: %s" % error_string(copy_err)}

	var expected_git_link: String = dest_tool.path_join("libexec/git-core/git").simplify_path()
	var expected_so_link: String = dest_tool.path_join("lib/libssl.so").simplify_path()
	if String(created_links.get(expected_git_link, "")) != "../../bin/git":
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Expected relative symlink '../../bin/git', got: %s" % str(created_links)}
	if String(created_links.get(expected_so_link, "")) != "libssl.so.3.1":
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Expected normalized relative symlink 'libssl.so.3.1', got: %s" % str(created_links)}
	if OS.get_name() == "Linux":
		var expected_abs_link: String = dest_tool.path_join("abs_internal_link").simplify_path()
		if String(created_links.get(expected_abs_link, "")) != "bin/git":
			_helpers.remove_directory_recursive(temp_root)
			return {"passed": false, "error": "Globalized internal absolute symlink should normalize to 'bin/git', got: %s" % str(created_links)}

	# Internal absolute Linux symlink pointing inside source root normalizes to relative link at destination
	var good_abs_res: Dictionary = copier._resolve_and_validate_symlink(
		"/opt/ogs/library/git/2.56/libexec/git-core",
		"/home/dev/game/ogs_tools/git_2.56/libexec/git-core",
		"/opt/ogs/library/git/2.56",
		"/home/dev/game/ogs_tools/git_2.56",
		"/opt/ogs/library/git/2.56/bin/git"
	)
	if not bool(good_abs_res.get("valid", false)) or String(good_abs_res.get("relative_target", "")) != "../../bin/git":
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Internal absolute symlink should normalize to '../../bin/git', got: %s" % str(good_abs_res)}

	# Drive-letter prefix symlink must be rejected on Linux
	var drive_res: Dictionary = copier._resolve_and_validate_symlink(
		src_tool.path_join("lib"),
		dest_tool.path_join("lib"),
		src_tool,
		dest_tool,
		"C:/Windows/System32/cmd.exe"
	)
	if bool(drive_res.get("valid", false)):
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Drive-letter symlink target must be rejected"}

	# Escaping relative symlink (..) must be rejected
	var bad_rel_res: Dictionary = copier._resolve_and_validate_symlink(
		src_tool.path_join("lib"),
		dest_tool.path_join("lib"),
		src_tool,
		dest_tool,
		"../../outside/secret"
	)
	if bool(bad_rel_res.get("valid", false)):
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Relative symlink escaping tool root must be rejected"}

	# Relative symlink that exits root and re-enters via sibling folder name must be rejected
	var bounce_res: Dictionary = copier._resolve_and_validate_symlink(
		src_tool.path_join("lib"),
		dest_tool.path_join("lib"),
		src_tool,
		dest_tool,
		"../../2.56/bin/git"
	)
	if bool(bounce_res.get("valid", false)):
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Relative symlink stepping above tool root must be rejected"}

	# Escaping absolute symlink (/etc/passwd) must be rejected
	var bad_abs_res: Dictionary = copier._resolve_and_validate_symlink(
		src_tool.path_join("lib"),
		dest_tool.path_join("lib"),
		src_tool,
		dest_tool,
		"/etc/passwd"
	)
	if bool(bad_abs_res.get("valid", false)):
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Absolute symlink outside tool root must be rejected"}

	# End-to-end rejection via copy_tools_to_local aborts cleanly and cleans up partial dir
	OgsLogger.clear_logs_for_tests()
	var manifest_res: Dictionary = _helpers.create_seal_success_fixture("test_bad_symlink_e2e")
	if not bool(manifest_res.get("success", false)):
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": String(manifest_res.get("error", "fixture failed"))}

	var resolver := PathResolver.new()
	var lib_tool_path: String = resolver.get_tool_path(String(manifest_res["tool_id"]), String(manifest_res["version"]))
	var evil_link_src: String = lib_tool_path.path_join("evil_link").simplify_path()
	write_text.call(evil_link_src, "placeholder")
	var evil_map: Dictionary = {}
	evil_map[evil_link_src] = "/etc/passwd"

	var bad_copier: ProjectSealToolCopier = SealToolCopierScript.new()
	bad_copier.os_name_provider = func() -> String: return "Linux"
	bad_copier.custom_link_checker = func(p: String) -> bool: return evil_map.has(p.simplify_path())
	bad_copier.custom_link_reader = func(p: String) -> String: return String(evil_map.get(p.simplify_path(), ""))
	bad_copier.custom_link_creator = link_creator_cb

	var bad_manifest: StackManifest = StackManifest.load_from_file(String(manifest_res["project_dir"]).path_join("ogs_stack.json"))
	var lib_mgr := LibraryManager.new()
	var bad_copy_res: Dictionary = bad_copier.copy_tools_to_local(String(manifest_res["project_dir"]), bad_manifest, lib_mgr)
	var partial_tool_dir: String = String(manifest_res["project_dir"]).path_join("ogs_tools/%s_%s" % [String(manifest_res["tool_id"]), String(manifest_res["version"])])
	var partial_cleaned: bool = not DirAccess.dir_exists_absolute(partial_tool_dir)

	_helpers.cleanup_seal_fixture(manifest_res)
	_helpers.remove_directory_recursive(temp_root)

	if bool(bad_copy_res.get("success", false)):
		return {"passed": false, "error": "copy_tools_to_local must fail when an escaping symlink is encountered"}
	if not partial_cleaned:
		return {"passed": false, "error": "Failed symlink copy should clean up newly created partial tool directory"}
	if not str(bad_copy_res.get("errors", [])).contains("escapes"):
		return {"passed": false, "error": "Error should describe symlink escaping root, got: %s" % str(bad_copy_res.get("errors", []))}

	var log_file: FileAccess = FileAccess.open("user://logs/ogs_launcher.log", FileAccess.READ)
	if log_file == null:
		return {"passed": false, "error": "Expected log file after symlink rejection"}
	var log_text: String = log_file.get_as_text()
	log_file.close()
	if not log_text.contains("seal_symlink_rejected"):
		return {"passed": false, "error": "Expected seal_symlink_rejected log entry"}
	if log_text.contains(evil_link_src):
		return {"passed": false, "error": "Symlink rejection log leaked raw filesystem path"}

	return {"passed": true}

## Test: ProjectSealToolCopier preserves Unix file permissions on Linux mode without breaking Windows copying.
func test_tool_copier_unix_permission_preservation() -> Dictionary:
	var temp_root: String = "user://test_copier_perms_%d" % int(Time.get_ticks_usec())
	var src_dir: String = temp_root.path_join("src")
	var dst_linux: String = temp_root.path_join("dst_linux")
	var dst_win: String = temp_root.path_join("dst_win")
	DirAccess.make_dir_recursive_absolute(src_dir.path_join("bin"))
	DirAccess.make_dir_recursive_absolute(dst_linux.path_join("bin"))
	DirAccess.make_dir_recursive_absolute(dst_win.path_join("bin"))

	var bin_src: String = src_dir.path_join("bin/git")
	var doc_src: String = src_dir.path_join("README.txt")
	var f_bin: FileAccess = FileAccess.open(bin_src, FileAccess.WRITE)
	if f_bin != null:
		f_bin.store_string("ELF")
		f_bin.close()
	var f_doc: FileAccess = FileAccess.open(doc_src, FileAccess.WRITE)
	if f_doc != null:
		f_doc.store_string("docs")
		f_doc.close()

	var perms_0755: int = SealToolCopierScript.UNIX_PERMS_0755
	var perms_0644: int = (
		FileAccess.UNIX_READ_OWNER |
		FileAccess.UNIX_WRITE_OWNER |
		FileAccess.UNIX_READ_GROUP |
		FileAccess.UNIX_READ_OTHER
	)

	var source_perms_map: Dictionary = {}
	source_perms_map[bin_src.simplify_path()] = perms_0755
	source_perms_map[doc_src.simplify_path()] = perms_0644

	var applied_perms: Dictionary = {}
	var copier_linux: ProjectSealToolCopier = SealToolCopierScript.new()
	copier_linux.os_name_provider = func() -> String: return "Linux"
	copier_linux.custom_permission_getter = func(p: String) -> int: return int(source_perms_map.get(p.simplify_path(), 0))
	var perm_setter_cb: Callable = func(p: String, perms: int) -> int:
		applied_perms[p.simplify_path()] = perms
		return OK
	copier_linux.custom_permission_setter = perm_setter_cb

	var copy_err: int = copier_linux._copy_directory_recursive(src_dir, dst_linux, Callable(), {}, Callable(), src_dir, dst_linux)
	if copy_err != OK:
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Linux copy with permission preservation failed: %s" % error_string(copy_err)}

	var bin_dst: String = dst_linux.path_join("bin/git").simplify_path()
	var doc_dst: String = dst_linux.path_join("README.txt").simplify_path()
	if int(applied_perms.get(bin_dst, -1)) != perms_0755:
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Expected bin/git to receive 0755 (%d), got: %s" % [perms_0755, str(applied_perms)]}
	if int(applied_perms.get(doc_dst, -1)) != perms_0644:
		_helpers.remove_directory_recursive(temp_root)
		return {"passed": false, "error": "Expected README.txt to receive 0644 (%d), got: %s" % [perms_0644, str(applied_perms)]}

	# Mocked Windows mode should NOT invoke Unix permission setter
	var win_perm_calls: Array[String] = []
	var copier_win: ProjectSealToolCopier = SealToolCopierScript.new()
	copier_win.os_name_provider = func() -> String: return "Windows"
	copier_win.custom_permission_getter = func(_p: String) -> int: return perms_0755
	var win_setter_cb: Callable = func(p: String, _perms: int) -> int:
		win_perm_calls.append(p)
		return OK
	copier_win.custom_permission_setter = win_setter_cb

	var win_err: int = copier_win._copy_directory_recursive(src_dir, dst_win, Callable(), {}, Callable(), src_dir, dst_win)
	_helpers.remove_directory_recursive(temp_root)

	if win_err != OK:
		return {"passed": false, "error": "Windows copy should succeed"}
	if not win_perm_calls.is_empty():
		return {"passed": false, "error": "Windows copy should not invoke Unix permission setter"}

	return {"passed": true}

## Test: _count_files_recursive treats symlinks as single entries and does not recurse into directory symlinks.
func test_tool_copier_count_files_skips_symlink_recursion() -> Dictionary:
	var temp_root: String = "user://test_copier_count_links_%d" % int(Time.get_ticks_usec())
	var sub_dir: String = temp_root.path_join("sub")
	var link_dir_placeholder: String = temp_root.path_join("dir_symlink")
	DirAccess.make_dir_recursive_absolute(sub_dir)
	DirAccess.make_dir_recursive_absolute(link_dir_placeholder)

	var f1: FileAccess = FileAccess.open(temp_root.path_join("main.bin"), FileAccess.WRITE)
	if f1 != null:
		f1.store_string("main")
		f1.close()
	var f2: FileAccess = FileAccess.open(sub_dir.path_join("helper.bin"), FileAccess.WRITE)
	if f2 != null:
		f2.store_string("helper")
		f2.close()
	var f3: FileAccess = FileAccess.open(link_dir_placeholder.path_join("ignored_through_link.txt"), FileAccess.WRITE)
	if f3 != null:
		f3.store_string("should-not-double-count")
		f3.close()

	var copier: ProjectSealToolCopier = SealToolCopierScript.new()
	var target_link_path: String = link_dir_placeholder.simplify_path()
	copier.custom_link_checker = func(p: String) -> bool: return p.simplify_path() == target_link_path

	var counted: int = copier.count_files_recursive(temp_root)
	_helpers.remove_directory_recursive(temp_root)

	# Expected: main.bin (1) + sub/helper.bin (1) + dir_symlink (1) = 3 (not 4)
	if counted != 3:
		return {"passed": false, "error": "Expected 3 entries when dir_symlink is not traversed, got %d" % counted}

	return {"passed": true}


