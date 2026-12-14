## MirrorRepositoryTests: Unit tests for MirrorRepository schema validation.

extends RefCounted
class_name MirrorRepositoryTests

const MirrorRepositoryScript = preload("res://scripts/mirror/mirror_repository.gd")

func run() -> Dictionary:
	## Runs MirrorRepository unit tests.
	var results = {"passed": 0, "failed": 0, "failures": []}
	_test_valid_repository(results)
	_test_missing_required_fields(results)
	_test_archive_url_repository(results)
	_test_missing_archive_source(results)
	_test_missing_sha256(results)
	_test_invalid_sha256(results)
	_test_valid_category(results)
	_test_invalid_category(results)
	_test_missing_category(results)
	_test_valid_info_url(results)
	_test_invalid_info_url(results)
	_test_platform_validation(results)
	_test_platform_id_mapping(results)
	_test_get_tools_for_platform(results)
	_test_get_tool_entry_platform_precedence(results)
	return results

func _expect(condition: bool, message: String, results: Dictionary) -> void:
	## Records test assertions.
	if condition:
		results["passed"] += 1
	else:
		results["failed"] += 1
		results["failures"].append(message)

func _test_valid_repository(results: Dictionary) -> void:
	## Valid repository should pass validation.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS Standard Profile",
		"tools": [
			{"id": "godot", "version": "4.3", "archive_path": "tools/godot/4.3/godot.zip", "executable_path": "godot.exe", "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
		]
	}
	var repo = MirrorRepositoryScript.from_dict(data)
	_expect(repo.is_valid(), "valid repository should pass", results)

func _test_missing_required_fields(results: Dictionary) -> void:
	## Repository missing required fields should fail validation.
	var data = {"schema_version": 1, "mirror_name": "", "tools": []}
	var errors = MirrorRepositoryScript.validate_data(data)
	_expect(errors.has("mirror_name_empty"), "should flag empty mirror_name", results)
	_expect(errors.has("tools_empty"), "should flag empty tools array", results)

func _test_archive_url_repository(results: Dictionary) -> void:
	## Repository with archive_url should pass validation.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS Remote",
		"tools": [
			{"id": "godot", "version": "4.3", "archive_url": "https://example.com/godot.zip", "executable_path": "godot.exe", "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
		]
	}
	var repo = MirrorRepositoryScript.from_dict(data)
	_expect(repo.is_valid(), "archive_url repository should pass", results)

func _test_missing_archive_source(results: Dictionary) -> void:
	## Repository entries missing archive_path and archive_url should fail.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.3"}
		]
	}
	var errors = MirrorRepositoryScript.validate_data(data)
	_expect(errors.has("tool_archive_source_missing:0"), "should flag missing archive source", results)

func _test_missing_sha256(results: Dictionary) -> void:
	## Missing sha256 should be rejected.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.3", "archive_path": "tools/godot/4.3/godot.zip", "executable_path": "godot.exe"}
		]
	}
	var errors = MirrorRepositoryScript.validate_data(data)
	_expect(errors.has("tool_sha256_missing:0"), "should flag missing sha256", results)

func _test_invalid_sha256(results: Dictionary) -> void:
	## Invalid sha256 should be rejected when present.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.3", "archive_path": "tools/godot/4.3/godot.zip", "executable_path": "godot.exe", "sha256": "bad"}
		]
	}
	var errors = MirrorRepositoryScript.validate_data(data)
	_expect(errors.has("tool_sha256_invalid:0"), "should flag invalid sha256", results)

func _test_valid_category(results: Dictionary) -> void:
	## Valid category field should be accepted.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.3", "category": "Engine", "archive_path": "tools/godot/4.3/godot.zip", "executable_path": "godot.exe", "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
		]
	}
	var repo = MirrorRepositoryScript.from_dict(data)
	_expect(repo.is_valid(), "valid category should be accepted", results)

func _test_invalid_category(results: Dictionary) -> void:
	## Empty category string should be rejected.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.3", "category": "", "archive_path": "tools/godot/4.3/godot.zip", "executable_path": "godot.exe", "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
		]
	}
	var errors = MirrorRepositoryScript.validate_data(data)
	_expect(errors.has("tool_category_invalid:0"), "should flag empty category", results)

func _test_missing_category(results: Dictionary) -> void:
	## Missing category field should be allowed (optional field).
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.3", "archive_path": "tools/godot/4.3/godot.zip", "executable_path": "godot.exe", "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
		]
	}
	var repo = MirrorRepositoryScript.from_dict(data)
	_expect(repo.is_valid(), "missing category should be allowed", results)

func _test_valid_info_url(results: Dictionary) -> void:
	## Valid info_url field should be accepted.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.3", "info_url": "https://godotengine.org/releases/4.3/", "archive_path": "tools/godot/4.3/godot.zip", "executable_path": "godot.exe", "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
		]
	}
	var repo = MirrorRepositoryScript.from_dict(data)
	_expect(repo.is_valid(), "valid info_url should be accepted", results)

func _test_invalid_info_url(results: Dictionary) -> void:
	## Empty info_url string should be rejected.
	var data = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.3", "info_url": "", "archive_path": "tools/godot/4.3/godot.zip", "executable_path": "godot.exe", "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}
		]
	}
	var errors = MirrorRepositoryScript.validate_data(data)
	_expect(errors.has("tool_info_url_invalid:0"), "should flag empty info_url", results)

func _test_platform_validation(results: Dictionary) -> void:
	## Optional platform field should validate as a non-empty string when present.
	var sha: String = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	var valid_data: Dictionary = {
		"schema_version": 1,
		"mirror_name": "OGS Dual-OS",
		"tools": [
			{"id": "godot", "version": "4.7.2", "platform": "win64", "archive_url": "https://example.com/godot-win64.zip", "executable_path": "godot.exe", "sha256": sha},
			{"id": "godot", "version": "4.7.2", "platform": "linux-x86_64", "archive_url": "https://example.com/godot-linux.tar.gz", "executable_path": "godot.x86_64", "sha256": sha},
			{"id": "blender", "version": "4.5.7", "archive_path": "tools/blender/4.5.7/blender.zip", "executable_path": "blender.exe", "sha256": sha}
		]
	}
	var valid_repo: MirrorRepository = MirrorRepositoryScript.from_dict(valid_data)
	_expect(valid_repo.is_valid(), "valid platform and omitted platform entries should pass validation", results)

	var invalid_empty: Dictionary = {
		"schema_version": 1,
		"mirror_name": "OGS",
		"tools": [
			{"id": "godot", "version": "4.7.2", "platform": "", "archive_path": "tools/godot/godot.zip", "executable_path": "godot.exe", "sha256": sha},
			{"id": "blender", "version": "4.5.7", "platform": "   ", "archive_path": "tools/blender/blender.zip", "executable_path": "blender.exe", "sha256": sha},
			{"id": "krita", "version": "5.3.3", "platform": 42, "archive_path": "tools/krita/krita.zip", "executable_path": "krita.exe", "sha256": sha}
		]
	}
	var errors: Array[String] = MirrorRepositoryScript.validate_data(invalid_empty)
	_expect(errors.has("tool_platform_invalid:0"), "should flag empty string platform at index 0", results)
	_expect(errors.has("tool_platform_invalid:1"), "should flag whitespace platform at index 1", results)
	_expect(errors.has("tool_platform_invalid:2"), "should flag non-string platform at index 2", results)

func _test_platform_id_mapping(results: Dictionary) -> void:
	## Verifies OS.get_name() mapping and safe fallback for unrecognized OS names.
	_expect(MirrorRepositoryScript.map_os_name_to_platform_id("Windows") == "win64", "Windows should map to win64", results)
	_expect(MirrorRepositoryScript.map_os_name_to_platform_id("Linux") == "linux-x86_64", "Linux should map to linux-x86_64", results)
	_expect(MirrorRepositoryScript.map_os_name_to_platform_id("macOS") == "macos", "macOS should map to macos", results)
	_expect(MirrorRepositoryScript.map_os_name_to_platform_id("FreeBSD") == "freebsd", "unrecognized OS should safely map to lowercase name", results)
	_expect(MirrorRepositoryScript.map_os_name_to_platform_id("") == "unknown", "empty OS name should map safely to unknown", results)

	var current_id: String = MirrorRepositoryScript.get_current_platform_id()
	_expect(not current_id.is_empty(), "get_current_platform_id should return non-empty string", results)
	if OS.get_name() == "Windows":
		_expect(current_id == "win64", "Windows host should resolve get_current_platform_id to win64", results)
	elif OS.get_name() == "Linux":
		_expect(current_id == "linux-x86_64", "Linux host should resolve get_current_platform_id to linux-x86_64", results)
	elif OS.get_name() == "macOS":
		_expect(current_id == "macos", "macOS host should resolve get_current_platform_id to macos", results)

func _test_get_tools_for_platform(results: Dictionary) -> void:
	## Verifies get_tools_for_platform filters dual-OS catalogs cleanly and handles legacy entries.
	var sha: String = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	var data: Dictionary = {
		"schema_version": 1,
		"mirror_name": "OGS Dual-OS",
		"tools": [
			{"id": "godot", "version": "4.7.2", "platform": "win64", "archive_url": "https://example.com/godot-win64.zip", "executable_path": "Godot.exe", "sha256": sha},
			{"id": "godot", "version": "4.7.2", "platform": "linux-x86_64", "archive_url": "https://example.com/godot-linux.tar.gz", "executable_path": "Godot.x86_64", "sha256": sha},
			{"id": "blender", "version": "5.2", "platform": "win64", "archive_url": "https://example.com/blender-win64.zip", "executable_path": "blender.exe", "sha256": sha},
			{"id": "blender", "version": "5.2", "platform": "linux-x86_64", "archive_url": "https://example.com/blender-linux.tar.xz", "executable_path": "blender", "sha256": sha},
			{"id": "audacity", "version": "3.7.7", "archive_url": "https://example.com/audacity-legacy.zip", "executable_path": "audacity.exe", "sha256": sha},
			{"id": "godot", "version": "4.3", "archive_url": "https://example.com/godot43-legacy.zip", "executable_path": "godot43-legacy.exe", "sha256": sha},
			{"id": "godot", "version": "4.3", "platform": "win64", "archive_url": "https://example.com/godot43-win64.zip", "executable_path": "godot43-win64.exe", "sha256": sha}
		]
	}
	var repo: MirrorRepository = MirrorRepositoryScript.from_dict(data)
	_expect(repo.is_valid(), "dual-OS repo should pass validation", results)

	var win_tools: Array[Dictionary] = repo.get_tools_for_platform("win64")
	_expect(win_tools.size() == 4, "win64 filter should return 4 tools (explicit win64 + non-overridden legacy)", results)
	var saw_legacy_godot43: bool = false
	var saw_explicit_godot43: bool = false
	for entry: Dictionary in win_tools:
		if String(entry.get("id", "")) == "godot" and String(entry.get("version", "")) == "4.3":
			if entry.has("platform"):
				saw_explicit_godot43 = true
			else:
				saw_legacy_godot43 = true
		_expect(String(entry.get("platform", "win64")) == "win64", "win64 filter must not return non-win64 entries", results)
	_expect(saw_explicit_godot43 and not saw_legacy_godot43, "explicit win64 entry should supersede legacy entry for same id+version", results)

	var linux_tools: Array[Dictionary] = repo.get_tools_for_platform("linux-x86_64")
	_expect(linux_tools.size() == 2, "linux-x86_64 filter should return only the 2 linux entries", results)
	for entry: Dictionary in linux_tools:
		_expect(String(entry.get("platform", "")) == "linux-x86_64", "linux filter must only return linux-x86_64 entries", results)

	var host_tools: Array[Dictionary] = repo.get_tools_for_platform()
	var expected_host_tools: Array[Dictionary] = repo.get_tools_for_platform(MirrorRepositoryScript.get_current_platform_id())
	_expect(host_tools.size() == expected_host_tools.size(), "default get_tools_for_platform should match get_current_platform_id()", results)

func _test_get_tool_entry_platform_precedence(results: Dictionary) -> void:
	## Verifies explicit platform preference and backward-compatible legacy fallback in get_tool_entry.
	var sha: String = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	var data: Dictionary = {
		"schema_version": 1,
		"mirror_name": "OGS Precedence Test",
		"tools": [
			{"id": "godot", "version": "4.3", "archive_url": "https://example.com/godot43-legacy.zip", "executable_path": "legacy.exe", "sha256": sha},
			{"id": "godot", "version": "4.3", "platform": "linux-x86_64", "archive_url": "https://example.com/godot43-linux.tar.gz", "executable_path": "godot.x86_64", "sha256": sha},
			{"id": "godot", "version": "4.3", "platform": "win64", "archive_url": "https://example.com/godot43-win64.zip", "executable_path": "godot_win64.exe", "sha256": sha},
			{"id": "blender", "version": "4.5.7", "archive_path": "tools/blender/blender.zip", "executable_path": "blender.exe", "sha256": sha},
			{"id": "vscodium", "version": "1.143.17232", "platform": "win64", "archive_url": "https://example.com/vscodium-win64.zip", "executable_path": "VSCodium.exe", "sha256": sha}
		]
	}
	var repo: MirrorRepository = MirrorRepositoryScript.from_dict(data)
	_expect(repo.is_valid(), "precedence repo should be valid", results)

	var win_godot: Dictionary = repo.get_tool_entry("godot", "4.3", "win64")
	_expect(String(win_godot.get("executable_path", "")) == "godot_win64.exe", "win64 lookup should prefer explicit win64 entry over earlier legacy entry", results)

	var linux_godot: Dictionary = repo.get_tool_entry("godot", "4.3", "linux-x86_64")
	_expect(String(linux_godot.get("executable_path", "")) == "godot.x86_64", "linux lookup should prefer explicit linux entry over earlier legacy entry", results)

	var legacy_win_blender: Dictionary = repo.get_tool_entry("blender", "4.5.7", "win64")
	_expect(String(legacy_win_blender.get("executable_path", "")) == "blender.exe", "omitted platform entry should match win64", results)

	var legacy_linux_blender: Dictionary = repo.get_tool_entry("blender", "4.5.7", "linux-x86_64")
	_expect(String(legacy_linux_blender.get("executable_path", "")) == "blender.exe", "omitted platform entry should act as fallback when no explicit entry exists", results)

	var win_only_on_linux: Dictionary = repo.get_tool_entry("vscodium", "1.143.17232", "linux-x86_64")
	_expect(win_only_on_linux.is_empty(), "explicit win64-only entry must not match linux-x86_64", results)

	var macos_godot: Dictionary = repo.get_tool_entry("godot", "4.3", "macos")
	_expect(String(macos_godot.get("executable_path", "")) == "legacy.exe", "unmatched platform falls back only to legacy entry when present", results)
