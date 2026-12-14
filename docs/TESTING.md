# Testing Guide

## Overview

The OGS Launcher uses a comprehensive test suite to ensure reliability and maintainability. Tests are categorized into **unit tests** (pure logic, no UI) and **scene tests** (integration tests with UI nodes).

For **manual user-facing tests** (UI workflows with sample projects), see [MANUAL_TESTING.md](MANUAL_TESTING.md).

## Running Tests

Execute the full test suite in headless mode:

**PowerShell (Windows) - Recommended:**
```powershell
$start = Get-Date; godot --headless --script res://tests/test_runner.gd 2>&1 | Select-Object -Last 10; $elapsed = ((Get-Date) - $start).TotalSeconds; Write-Host "Exit code: $LASTEXITCODE (execution time: $elapsed seconds)"
```

This command:
- Captures stdout and stderr with `2>&1`
- Pipes output to force proper handling
- Measures and displays execution time
- Shows the last 10 lines of output plus exit code

**Bash (Linux/macOS):**
```bash
godot --headless --script res://tests/test_runner.gd
```

Expected output:
```
TestRunner: Test library isolated to C:\Users\[user]\AppData\Local/OGS_TEST/Library
tests passed: 2813
tests failed: 0
TestRunner: Cleaned up test library at C:\Users\[user]\AppData\Local/OGS_TEST/Library
```

The test runner automatically exits when complete (~3.4-4.6 seconds) without requiring manual termination.

**Notes:**
- You may see `ERROR: Parse JSON failed` messages during test runs. These are expected from tests that validate invalid JSON handling.
- The test runner uses `_process()` callback to ensure proper scene tree initialization before calling `quit()`, allowing clean process termination on all platforms.

## Test Library Isolation

**Important:** Tests use a completely isolated library directory to prevent any conflicts with production data or other running instances of OGS Launcher.

### How It Works

1. **test_runner.gd** automatically sets environment variable `OGS_LIBRARY_ROOT` to an isolated test path before running any tests
2. **PathResolver.get_library_root()** checks for this environment variable first:
   - If `OGS_LIBRARY_ROOT` is set → all tests use that path
   - If not set → falls back to normal production paths
3. All tests operate within this isolated directory (typically `%LOCALAPPDATA%\OGS_TEST\Library` on Windows, or `~/.local/share/godot/app_userdata/.../OGS_TEST/Library` / `$XDG_DATA_HOME/...` on Linux via `OS.get_user_data_dir()`)
4. After all tests complete, **test_runner.gd automatically cleans up** the entire test library directory

### Production Safety

✅ **Your production library (`%LOCALAPPDATA%/OGS/Library` on Windows, `~/.config/ogs-launcher/library` on Linux) is never touched by tests**
✅ **Can safely run tests while the real OGS Launcher is running**
✅ **No resource conflicts or data loss risk**
✅ **Each test run starts with a clean slate and leaves no residue**

### Custom Test Library Path

For advanced scenarios, you can override the test library path with your own:

**PowerShell:**
```powershell
$env:OGS_LIBRARY_ROOT = "C:\MyTestLibrary"
godot --headless --script res://tests/test_runner.gd
```

**Bash:**
```bash
export OGS_LIBRARY_ROOT=/tmp/ogs_test_lib
godot --headless --script res://tests/test_runner.gd
```

The test runner will clean up this custom path after tests complete.

## Test Categories

### Unit Tests (Fast, No Scene)

Unit tests validate pure logic without instantiating UI nodes. These run quickly and focus on data validation, parsing, and business logic.

**Current unit test suites (31 total, 38 suites across all categories, 2813 passing tests):**

- **[tests/stack_manifest_tests.gd](tests/stack_manifest_tests.gd)** - Validates `ogs_stack.json` loading, schema compliance, and error codes.
  - Valid manifests pass
  - Required fields enforced (schema_version, stack_name, tools)
  - Float schema_version handling (1.0 accepted, 1.5 rejected)
  - Invalid JSON/types rejected
  - SHA-256 checksum validation
  - Tool entry validation

- **[tests/ogs_config_tests.gd](tests/ogs_config_tests.gd)** - Validates `ogs_config.json` loading and offline mode detection.
  - Valid configs load correctly
  - Missing files return defaults (no error)
  - Float schema_version handling
  - Invalid JSON rejected
  - Boolean type enforcement for offline flags
  - Allowlist parsing and validation (`allowed_hosts`, `allowed_ports`)

- **[tests/stack_generator_tests.gd](tests/stack_generator_tests.gd)** - Validates manifest generation and serialization.
  - Default manifest contains standard tools
  - JSON pretty-printing (newlines, tabs)
  - JSON compact mode (no whitespace)
  - save_to_file() writes and returns true

- **[tests/tool_launcher_tests.gd](tests/tool_launcher_tests.gd)** - Validates tool process spawning logic.
  - Missing/empty path fields rejected
  - Invalid project directory rejected
  - Nonexistent tool executable rejected
  - Tool-specific arguments built correctly (Godot, Git, VSCodium, Blender, unknown)
  - Git launch arguments include `--cd=<project_dir>` on Windows and omit `--cd` on Linux
  - VSCodium launch arguments include workspace project path, optional target file, and `--no-sandbox` on Linux (for Ubuntu 26.04 LTS AppArmor compatibility)
  - Fallback executable discovery for Git (`git-bash.exe`, `cmd/git.exe`, `bin/git.exe`, `bin/git`), VSCodium (`VSCodium.exe`, `codium`, `bin/codium`), GIMP (`AppRun` on Linux, `bin/gimp`, `gimp`), and unpacked Linux AppImages (`AppRun` for `krita`, `gimp`, `audacity`, and generic tool directories)
  - Cross-platform portable Git wiring (`_configure_vscodium_git`) into `.vscode/settings.json` (`bin/git` on Linux, `cmd/git.exe` on Windows, and preferring CLI binaries over `git-bash.exe` in local `ogs_tools/`)
  - Interactive Linux Git terminal launch (`find_linux_terminal()`, `build_linux_git_terminal_command()`): validates preference order (`x-terminal-emulator`, `gnome-terminal`, `kgx`, `konsole`, `xfce4-terminal`, `xterm`), POSIX-quoted `project_dir`, `PATH` prepending, and `LaunchError.TOOL_NOT_FOUND` when no terminal emulator exists
  - Pre-launch Unix execute permission guard (`ensure_unix_execute_permission()`): restores `UNIX_EXECUTE_OWNER` (preserving read/write bits or falling back to `0755`), skips Windows, and propagates permission failures cleanly
  - Central Library `ogs_metadata.json` `executable_path` traversal rejection via `PathUtils.is_path_under_root()`
  - Recursive Godot project discovery (`_find_first_project_godot`) skips `ogs_tools/` directory while discovering `project.godot` files in developer directories (including `tools/`)
  - Local toolchain resolution (`resolve_local_ogs_tool`): checks `<project_dir>/ogs_tools/<id>_<version>/` using `ogs_metadata.json` (`executable_path`), fallback heuristic executable discovery, missing directory handling, and directory traversal rejection
  - Force offline launch resolution (`_test_launch_local_ogs_tools_and_force_offline`): verifies tool execution resolves from local `ogs_tools/` when `path` is omitted in `ogs_stack.json`, and returns `LaunchError.TOOL_NOT_FOUND` while strictly blocking Central Library fallback when `force_offline == true`
  - Absolute paths used as-is (no project directory joining)
  - Relative paths joined with project directory

- **[tests/offline_enforcer_tests.gd](tests/offline_enforcer_tests.gd)** - Validates offline enforcement state and network guard behavior.
  - Null config resets enforcement
  - offline_mode and force_offline enable enforcement
  - Disabled config keeps enforcement off
  - Guard allows when online and blocks when offline
  - Config-driven allowlist application and secure default fallback

- **[tests/tool_downloader_tests.gd](tests/tool_downloader_tests.gd)** - Validates that download attempts are blocked in offline mode and library integration.
  - Downloader initialization with mirror URL
  - Offline mode blocks download attempts
  - Mirror configuration validation
  - Result structure validation
  - Existing tool detection (early return without network access)

- **[tests/tool_config_injector_tests.gd](tests/tool_config_injector_tests.gd)** - Validates tool-specific offline config injection.
  - Blender launch args include python override
  - Godot cache-backed editor settings and offline feature profile are written under `user://ogs_offline_godot/` and cleaned up
  - Krita and Audacity placeholder overrides are written
  - VSCodium launch args include `--disable-telemetry` when offline enforcement is active

- **[tests/socket_blocker_tests.gd](tests/socket_blocker_tests.gd)** — Validates socket blocking behavior.
  - Offline blocks socket creation
  - Online creates sockets without connecting (when allowlisted)
  - Online blocks hosts not on the allowlist

- **[tests/logger_tests.gd](tests/logger_tests.gd)** — Validates structured logging behavior.
  - Writes JSON logs
  - Enforces level filtering

- **[tests/path_resolver_tests.gd](tests/path_resolver_tests.gd)** — Validates cross-platform path resolution for the library system.
  - Library root path resolution (Windows %LOCALAPPDATA%, Unix ~/.config)
  - Environment variable override (`OGS_LIBRARY_ROOT` for test isolation)
  - Tool path construction
  - Path normalization (backslash handling)
  - Tool existence checking
  - Available tools discovery
  - Available versions discovery

- **[tests/library_manager_tests.gd](tests/library_manager_tests.gd)** — Validates central library management operations.
  - Tool discovery and querying
  - Version enumeration
  - Tool existence validation
  - Tool metadata retrieval (path, size, modification time)
  - Tool validation with integrity checks
  - Library summary generation
  - Cross-platform `resolve_git_executable()` resolution (`bin/git` on Linux vs `cmd/git.exe` on Windows)

- **[tests/tool_extractor_tests.gd](tests/tool_extractor_tests.gd)** - Validates multi-format tool archive extraction, security checks, and Unix permissions.
  - Multi-format `validate_archive()` and `extract_to_library()` acceptance/rejection across mocked Windows, macOS, and Linux host OSes (`.zip`, `.tar.gz`, `.tgz`, `.tar.xz`, `.AppImage`, and unsupported formats)
  - Tarball listing parsing (GNU and BSD formats, symlinks, hardlinks) and pre-extraction rejection of empty paths, absolute paths, drive colons, `..` traversal, disallowed entry types (`b`, `c`, `p`, `s`), and escaping symlinks/hardlinks
  - Single-root wrapper detection (`--strip-components` calculation with and without trailing slashes or leading `./` prefixes)
  - Mockable `/bin/tar` and `.AppImage` (`--appimage-extract`) command orchestration, progress callbacks, cooperative cancellation, staging flattening (`AppRun` `0755`), and staging cleanup on success/failure/cancellation
  - Linux `.zip` `0755` executable permission restoration across `target_dir` and `target_dir/bin/` (with Windows no-op verification) and zip-slip regression coverage
  - Error handling for missing archives, parameter traversal validation, and nested `.zip` archive structure handling

- **[tests/project_environment_validator_tests.gd](tests/project_environment_validator_tests.gd)** - Validates project environment readiness for launching.
  - Environment validation against library state
  - Missing tool detection from ogs_stack.json
  - Local ogs_tools/ validation success: verifies validation succeeds when tools are present in `<project_dir>/ogs_tools/<id>_<version>/` even when path is omitted in ogs_stack.json
  - Missing local ogs_tools/ failure: verifies validation reports tools missing when use_project_tools == true and tools are missing from ogs_tools/
  - Library accessibility checking
  - Download list generation for hydration
  - Error reporting and validation structure

- **[tests/library_hydrator_tests.gd](tests/library_hydrator_tests.gd)** — Validates library hydration workflow for missing tools.
  - Tool missing detection and batch processing
  - Download list generation from environment validator
  - Error handling for offline mode
  - Empty library handling
  - Hydration workflow integration

- **[tests/project_sealer_tests.gd](tests/project_sealer_tests.gd)** - Validates "Seal for Delivery" workflow.
  - Seal project rejects missing ogs_stack.json
  - Seal project rejects missing tools in library
  - Seal project rejects invalid manifest
  - Seal project validates against library state
  - Offline config generation with force_offline flag
  - Tools copied from library to project
  - Real zip archive is created on successful seal
  - Sealed zip contains expected project/config/tool files
  - Packaging lifecycle log events are emitted
  - Sealed zip path returned in result
  - Path handling with and without trailing slashes
  - Result structure validation (success, errors, sealed_zip, tools_copied, project_size_mb)
  - Tool copier pre-counting and monotonic progress updates from 0 to total files
  - Archiver packaging progress updates from 0 to total files
  - Sealer forwarding two-phase progress events across tool copying and ZIP creation
  - Zero-file edge case handling reporting 100% cleanly without division by zero
  - Cooperative thread cancellation during Step 1 tool copying aborting prompt file copying and cleaning up partial tool folders
  - Cooperative thread cancellation during Step 2 zip archiving deleting partial ZIP archives and restoring pre-seal project state
  - Pre-seal filesystem snapshot capturing pre-existing ogs_tools/ subdirectories and ogs_config.json
  - Full disk state rollback upon user cancellation or mid-seal failure restoring pre-seal project snapshot
  - Preservation of pre-existing ogs_tools subdirectories and user notes during rollback
  - Preservation of developer-authored tools/ directories and custom automation scripts (e.g. tools/build_helper.py) untouched during rollback
  - Clean deletion of newly copied tool directories, partial `.zip` or `.tar.gz` archives, and transient offline configurations
  - Linux `.tar.gz` archive naming (`<Project>_Sealed_<Timestamp>.tar.gz`), `/bin/tar -czf` command invocation, `Step 2/2: Creating archive` progress reporting, and `archive_path` / `zip_path` metadata via mocked host-OS and command-runner seams
  - Cooperative cancellation and non-zero `/bin/tar` exit code cleanup deleting partial `.tar.gz` artifacts
  - `ProjectSealer` `sealed_archive` and `sealed_zip` metadata and rollback cleanup for `.tar.gz` failures
  - Symlink-safe rollback deletion (`ProjectSealer._remove_dir_recursive`) unlinking file and directory symlinks without descending outside `ogs_tools/`
  - `ProjectSealToolCopier` symlink containment validation (accepting safe relative/internal links and rejecting drive prefixes, `..` escapes, bounce escapes, and external absolute paths), normalized relative link recreation, and end-to-end rollback with redacted `seal_symlink_rejected` logging
  - `ProjectSealToolCopier` Unix file permission preservation (`0755` / `0644`) on Linux mode without altering Windows copying
  - Symlink-safe recursive file counting (`count_files_recursive`) counting symlinks as single entries without traversing directory symlinks

- **[tests/mirror_repository_tests.gd](tests/mirror_repository_tests.gd)** - Validates local and remote `repository.json` loading, schema compliance, and platform filtering.
  - Valid manifests load correctly
  - Schema version enforcement (must be 1)
  - Mirror name validation (required, non-empty)
  - Tools array validation (required, non-empty)
  - Tool entry validation (id, version, archive_path or archive_url required)
  - Optional `platform` field validation (`tool_platform_invalid:<index>` when empty or non-string)
  - Host OS mapping via `map_os_name_to_platform_id()` and `get_current_platform_id()` (`win64`, `linux-x86_64`, `macos`, lowercase/unknown fallback)
  - Platform-filtered catalog queries via `get_tools_for_platform()` (explicit platform override of legacy omitted-`platform` entries on `win64`)
  - Explicit vs legacy fallback precedence in `get_tool_entry()` preserving backward compatibility for schema v1 single-OS manifests
  - SHA-256 checksum required and format validation (64 lowercase hex chars)
  - Tool size validation (positive integer)
  - Error code generation for invalid schemas

- **[tests/mirror_path_resolver_tests.gd](tests/mirror_path_resolver_tests.gd)** — Validates safe path resolution for mirrors.
  - Default mirror root paths (Windows: %LOCALAPPDATA%/OGS/Mirror, Unix: ~/.config/ogs-launcher/mirror)
  - Path safety checks (rejects .. and absolute paths)
  - Case-insensitive path containment validation
  - Archive path resolution and validation
  - Security: prevents directory traversal attacks

- **[tests/mirror_hydrator_tests.gd](tests/mirror_hydrator_tests.gd)** - Validates offline mirror tool installation.
  - Mirror repository loading and validation
  - Dual-OS local mirror hydration selecting host-platform entries and rejecting non-host tools
  - Legacy schema v1 fallback hydration when `platform` is omitted
  - Multi-extension archive staging preservation (`.zip`, `.tar.gz`, `.tgz`, `.tar.xz`, `.AppImage`) via `BaseHydrator` helpers
  - `ogs_metadata.json` (`{"executable_path": ...}`) creation in installed tool directory on local mirror install
  - Archive existence checking
  - SHA-256 hash verification
  - ZIP extraction with safe path handling
  - Common-root prefix stripping for nested archives
  - Tool installation signals (started, completed)
  - Hydration lifecycle status updates

- **[tests/remote_mirror_hydrator_tests.gd](tests/remote_mirror_hydrator_tests.gd)** - Validates remote mirror hydration behavior.
  - Missing repository URL is rejected
  - Invalid repository JSON fails validation
  - Missing archive file reports failures
  - Loopback HTTP integration test validates remote download to file, SHA-256 verification, library extraction, and progress reporting
  - Shared `BaseHydrator.extract_archive_suffix()` parsing across `.zip`, `.tar.gz`, `.tgz`, `.tar.xz`, `.AppImage` (case-insensitive, query/fragment stripping, `.zip` default fallback)
  - Host-platform entry selection and `ogs_metadata.json` creation from dual-OS remote repositories
  - Multi-extension staging preservation across loopback HTTP downloads with query/fragment URLs

- **[tests/progress_controller_tests.gd](tests/progress_controller_tests.gd)** - Validates download and installation progress tracking and UI updates.
  - Inline progress registration and tracking state
  - Basic progress updates and percentage calculations
  - Indeterminate progress and formatting for unknown or zero total bytes
  - Automatic transition to installation phase upon download completion
  - Manual phase transitions and signal emission (completed, cancelled)
  - Concurrent multi-tool tracking isolation

- **[tests/tool_category_mapper_tests.gd](tests/tool_category_mapper_tests.gd)** - Validates tool category classification and display names.
  - Supports "Code" category across category validation and `get_all_categories()`
  - Fallback mappings for `git` -> `Code` and `vscodium` -> `Code`
  - Canonical tool display name formatting via `get_display_name()` (e.g., "Git", "VSCodium", "GIMP")

- **[tests/tools_controller_tests.gd](tests/tools_controller_tests.gd)** - Validates Tools page controller tracking, offline scanning, and categorization.
  - Download tracking state (active/inactive)
  - Missing tool download rejection
  - Duplicate download suppression
  - Repository data availability flag
  - Tool categorization for "Code" category tools
  - Defensive dynamic bucket creation for unknown or future categories
  - Library scanning on initialization (`_init`) and failure fallback (`_finalize_refresh(false)`)
  - Offline tool categorization merging locally installed tools when remote catalog is unavailable
  - Tool deduplication and installed flag preservation when present in both catalog and local library
  - Lifecycle cleanup and cancellation of active in-flight `HTTPRequest` nodes
  - Successful repository fetch updating `_is_online = true` and emitting `connectivity_checked` signal
  - Dual-OS `repository.json` host-platform filtering in `_on_repository_fetched()` and `get_categorized_tools()` without duplicate cards
  - Host-platform resolution and non-host tool rejection in `download_tool()`

- **[tests/onboarding_wizard_tests.gd](tests/onboarding_wizard_tests.gd)** - Validates first-run detection behavior, dialog layout, and brand visuals for onboarding wizard.
  - Returns false when library has visible entries
  - Returns true when library only contains hidden or empty directories
  - Dialog scene structure, dimensions (min 540x380), brand logo (48x48 centered aspect ratio), starter stack preview cards (Godot, Blender, GIMP, Audacity, Krita, VSCodium), and unified horizontal action button layout
  - Start action triggers wizard_completed signal, writes completion flag, and generates default tool directories (godot 4.7.2, blender 4.2)
  - Skip for Now action marks wizard complete, hides dialog, and emits completion signal
  - Custom action add_button fallback for skip workflows

- **[tests/seal_controller_tests.gd](tests/seal_controller_tests.gd)** - Validates SealController thread lifecycle, confirmation workflow, progress feedback, typography, and safety.
  - Thread joined cleanly when controller freed during active execution
  - Predelete handler safe when no thread is active
  - Finished-but-started thread joined and cleared during predelete
  - Thread start failure clears state and emits failure
  - Dialog freed while thread is alive exits safely without crashing
  - Typography hierarchy (StatusLabel 18px headline, OutputLabel 14px muted #9CA3AF) and SealProgressBar layout properties in `main.tscn`
  - Progress bar visibility lifecycle and close button disabled state during sealing, success, and error transitions
  - Canonical tool display naming via ToolCategoryMapper in success summary
  - Active async sealing lifecycle keeps action button enabled with text "Cancel", hides duplicate cancel button, and keeps progress bar visible until thread completion
  - Active Cancel button lifecycle during background sealing, keeping the primary action button enabled with text "Cancel"
  - Immediate button disablement on click to prevent duplicate cancellation triggers
  - Status label updates displaying "Cancelling and restoring project state..." during cooperative rollback
  - Controller state reporting via is_cancelling() and is_cancel_requested()
  - Worker thread joining and dialog transition back to an enabled "Close" button upon cancellation and rollback completion
  - Safe thread cancellation and joining on NOTIFICATION_PREDELETE without memory leaks or warnings
  - Dialog dismissal when "Close" is pressed following cancellation
  - Pre-seal confirmation state presentation displays project name, canonical tools, and multi-minute packaging advisory notice without launching worker thread
  - Cancel flow dismisses SealDialog without modifying project files or launching worker thread
  - Confirm flow transitions dialog in-place to active sealing progress and initiates background packaging
  - Window close_requested signal interception blocks unexpected modal dismissal during active sealing
  - Window chrome configuration verifies borderless, unresizable, dialog flags, and styled in-dialog HeaderBar layout in `main.tscn`
  - Two-phase determinate progress updates: 0% to 100% for Step 1/2, resetting to 0% and advancing to 100% for Step 2/2
  - StatusLabel and OutputLabel formatted with "Step 1/2: Copying tools (X of Y files)" and "Step 2/2: Creating ZIP archive (X of Y files)"
  - Thousands comma formatting for large file counts (e.g. 1,234 of 5,678 files)
  - Zero-file edge case handling reporting 100% cleanly without division by zero
  - Error occurrence cleanly hiding progress bar, displaying error details, and re-enabling Close button
  - Host-OS-aware confirmation notice copy (`.tar.gz` on Linux vs `.zip` on Windows via `os_name_provider`)
  - Completion view display and `shell_open_handler` parent folder navigation for both `sealed_archive` (`.tar.gz`) and legacy `sealed_zip` (`.zip`) keys
  - Linux `Step 2/2: Creating archive` progress label formatting
  - Asynchronous Linux sealing emitting `seal_completed(true, <tar_gz_path>)` and wiring Open Sealed Folder navigation

- **[tests/tools_page_controller_tests.gd](tests/tools_page_controller_tests.gd)** - Validates ToolsPageController thread lifecycle, cleanup, and dynamic count badges.
  - Predelete joins active tool removal thread
  - Cleanup safe when removal thread is null
  - Main scene pre-quit cleanup triggers controller cleanup
  - Dynamic tab title count badge formatting across empty catalog, partially installed, and updated catalog states (`Installed (X)` / `Download (Y)`)
  - Empty state visibility toggles: verifies that `InstalledEmptyState` is visible and `InstalledContent` is hidden when 0 tools are installed, and vice versa when 1+ tools are installed
  - Central Library footer visibility and path resolution: verifies that `LibraryFooter` is persistently visible across empty (0 tools) and populated (1+ tools) states, accurately displays the formatted Central Library path via `PathResolver` and `PathUtils`, populates management warning text, and resolves via fallback lookup when not explicitly bound in `UIDeps`
  - Browse Available Tools action: verifies clicking "Browse Available Tools" switches active tools tab to the Download tab (`current_tab = 1`)
  - Dynamic category section and divider visibility: verifies empty category sections are hidden, single visible category hides all dividers, and dividers appear strictly between visible sections with leading, trailing, and consecutive dividers suppressed

- **[tests/file_type_mapper_tests.gd](tests/file_type_mapper_tests.gd)** - Validates FileTypeMapper extension mapping and exclusions.
  - VSCodium supported extensions recognized (gd, cs, gdshader, shader, txt, md, csv, json, yaml, yml, toml) in lowercase and uppercase
  - Non-text extensions (png, exe, tscn, tres) rejected
  - Internal metadata files (ogs_stack.json, ogs_config.json, ogs_metadata.json) and extensions (.import, .uid, .cfg, .tres, .tscn) excluded
  - Direct query maps text/script extensions to vscodium, project.godot to godot, and asset files to binary tools
  - Stack-aware tool queries require vscodium presence in active tools for text/script mapping while Godot-only stacks return empty string
  - Tool to extension mapping returns txt for vscodium (case-insensitive) and empty string for godot

- **[tests/path_utils_tests.gd](tests/path_utils_tests.gd)** - Validates cross-platform path normalization and root containment validation (8 tests).
  - Normalizes mixed Windows backslashes and Unix forward slashes to uniform forward slashes
  - Converts pure Windows backslash paths to forward slashes (including root drives like `C:\` to `C:/`)
  - Preserves pure forward slash paths and Unix root paths
  - Collapses repeated slashes and removes non-root trailing slashes
  - Safely handles empty strings and trims leading/trailing whitespace
  - Normalizes relative paths and simplifies parent traversals
  - Preserves Godot URI schemes (`res://`, `user://`) while normalizing path components
  - Validates root directory containment via `is_path_under_root()` (case-sensitive on Linux/Unix, case-insensitive on Windows)

- **[tests/release_packaging_tests.gd](tests/release_packaging_tests.gd)** - Validates dual-OS release packaging contracts, export presets, semantic version rules, and workflow files.
  - Both `"Windows Desktop"` (`[preset.0]`) and `"Linux"` (`[preset.1]`, `platform="Linux"`, `binary_format/architecture="x86_64"`, `export_path="artifacts/release/OGS-Launcher-linux-x86_64/OGS-Launcher.x86_64"`) presets defined in `export_presets.cfg` without hardcoded Windows/POSIX paths or private keys
  - Strict semantic version validation (`X.Y.Z`) accepting clean numbers and rejecting `v` prefix or `-alpha` suffix
  - `build_release_package.ps1` parameterization (`-Version`, `-GodotPath`, `-RcEditPath`, `-SkipTests`, `-SkipZip`) and Windows artifact naming
  - `build_release_package.sh` contract: strict LF line endings (zero CR bytes), bash shebang + `set -euo pipefail`, `--version`, `--godot-path`, `--skip-tests`, `--skip-archive`, `"Linux"` export, `chmod 0755`, `.tar.gz` + `sha256sum`, and `.gitattributes` `*.sh text eol=lf` enforcement
  - Version synchronization between `ProjectSettings` `application/config/version`, `build_release_package.ps1`, and `build_release_package.sh`
  - Clean `README.txt` generation and retirement of `README_ALPHA.txt` and `build_alpha_package.ps1`
  - Valid multi-size Windows icon file presence at `Images/logo.ico`
  - Canonical `docs/RELEASE_PACKAGING.md` presence and retirement of `docs/ALPHA_PACKAGING.md`
  - Dual-OS GitHub Actions CI (`.github/workflows/ci.yml`: `windows-latest` + `ubuntu-latest`), Release (`.github/workflows/release.yml`: `build-win64`, `build-linux64`, `needs: [build-win64, build-linux64]`, `.zip.sha256`, `.tar.gz.sha256`), and `.agents/skills/release-management/SKILL.md` four-asset checklist

- **[tests/remote_project_cloner_tests.gd](tests/remote_project_cloner_tests.gd)** - Validates RemoteProjectCloner service and PortableGit resolution (17 tests).
  - Valid remote URLs accepted across https://, http:// (local LAN mirrors), ssh://, and SCP-style syntax
  - Disallowed URLs rejected: empty strings, argument injection (- prefix), local paths, traversal sequences, file://, ext::, and shell metacharacters
  - Repo slug extraction and sanitization across various URL formats and trailing slashes
  - Folder collision resolution: incremental folder name suggestion (slug, slug-1, slug-2)
  - Target path boundary validation: ensures targets stay strictly within destination root
  - PortableGit executable resolution in Central Library and semantic version comparison
  - Air-gap blocking: OfflineEnforcer.is_offline() blocks clone operations immediately with error code offline
  - Two-phase clone flow with mocked commands: verifying phase, show HEAD:ogs_stack.json, and checkout phase
  - Fallback from blobless clone (--filter=blob:none) to standard no-checkout clone
  - Missing or invalid root ogs_stack.json manifests rejected before checkout and target directory purged safely
  - Working tree checkout failure handling and cancellation teardown killing child process
  - Target directory pre-existence rejection and defensive directory deletion bounded by destination root

- **[tests/remote_project_dialog_tests.gd](tests/remote_project_dialog_tests.gd)** - Validates RemoteProjectDialogController UI flow and modal lifecycle (12 tests).
  - Dialog hierarchy instantiation: modal ConfirmationDialog (exclusive, unresizable), MarginContainers, LineEdits, Browse button, status label, progress bar, missing-Git prompt, and collision dialog
  - Autowrap mode (AUTOWRAP_WORD_SMART) and explicit horizontal minimum size constraints (480px, 440px) on labels to prevent vertical and horizontal layout inflation
  - MarginContainer padding (10px on all sides) around clone dialog and collision dialog internal controls
  - Bounded dialog opening dimensions (540x280 and 480x160 targets) and visible, accessible action buttons (OK/Continue, Cancel)
  - URL input validation and Clone button state transitions (disabled for empty/whitespace, enabled for valid URL)
  - Destination folder pre-filling with configured Primary Projects Folder and manual override via browse dialog
  - Subfolder collision detection and incremental folder name suggestion (slug-1, slug-2)
  - Validation failure keeps dialog open with intact URL input
  - Manifest failure preserves entered URL and re-enables inputs
  - Cancellation during active clone invokes cloner cancel and restores idle controls
  - Successful clone closes modal dialog and emits clone_completed signal
  - Missing-Git guided dialog emits tool_view_requested upon "Go to Tools" confirmation
  - OfflineEnforcer active state blocks opening clone dialogs

- **[tests/layout_controller_tests.gd](tests/layout_controller_tests.gd)** - Validates LayoutController active highlight styling, navigation switching, and footer updates (6 tests).
  - Setup initializes active highlight on Projects button with 3px primary blue border (`Color(0.35, 0.68, 0.95)`) and elevated dark background (`Color(0.18, 0.22, 0.28)`)
  - Inactive navigation buttons receive flat dark stylebox with 0px left border and muted text color
  - Page navigation (`navigate_to`) updates active highlight on target button and restores inactive styling on previous button
  - Stylebox properties verification for active and normal styles via getters
  - Global connectivity status updates (`update_connectivity_status`): "● Online" in green (`Color(0.3, 0.85, 0.45)`), "● Offline" in amber (`Color(1.0, 0.6, 0.2)`), and enforcement tooltips
  - Version label updates (`update_version`) reflecting application version
  - Cleanup routine disconnects button signals and removes theme stylebox and font color overrides

### Scene Tests (Integration with UI)

Scene tests instantiate UI nodes and verify controller behaviors. These are similar to Unity's "Play Mode tests" but run headlessly in Godot.

**Current scene test suites:**

- **[tests/projects_controller_scene_tests.gd](tests/projects_controller_scene_tests.gd)** - Validates Projects page controller logic.
  - Add Local Project requires ogs_stack.json (auto-generates missing ogs_config.json on disk with default offline policies)
  - Missing ogs_stack.json or empty folder rejected with appropriate status
  - Valid sample project adds to persistent Projects list and auto-selects
  - New Project creates scaffold under resolved Primary Projects Folder and auto-adds to library
  - Creating a new project honors configured Primary Projects Folder while test root override takes precedence
  - Persisted project index reloads on next setup
  - Remove Project updates list and persisted index immediately
  - Add Tool and Remove Tool update project `ogs_stack.json` and refresh the tools list
  - Add Tool dialog uses list-based selection and preserves action button state
  - Add Tool candidates include fallback local sources when remote catalog data is unavailable
  - Code category tools (`git`, `vscodium`) bypass creating empty `assets/Code/*` directories
  - Launch button disabled initially with prompt text "Select a Tool to Launch"
  - Launch button remains disabled upon valid project selection until a tool or launchable file is selected
  - Launch with no selection -> error message, preserving disabled prompt state
  - Tool selection in `project_tools_list` sets active launch tool ID, clears explorer target path, and deselects the project explorer tree
  - Direct launch from `project_tools_list` runs installed tools at the project root without requiring explorer file selection
  - Double-click item activation launches the selected tool immediately at the project root
  - Project switching, list repopulation, and launch button disable handlers reset launch tool ID and launch target path to prevent state leakage
  - Bidirectional mutual deselection synchronizes selection states between `project_tools_list` and `explorer_tree`
  - Double-click file activation in project explorer triggers launch targeting the activated file
  - New file creation in projects with VSCodium creates empty files on disk and defaults extensionless files to .txt with VSCodium launch state
  - Three-button toolbar layout (Add Local Project, Add Remote Project, New Project) located in `ProjectsTabs/Project Library/ProjectsControls` with equal size flags and 16px separation
  - Status bar (`ProjectsStatusBar`) located as child index 0 of `Project Details` directly above `ProjectDetailsTabs`
  - Missing-Git detection opens guided dialog and "Go to Tools" emits navigation hook
  - Offline mode disabling and descriptive tooltip enforcement on AddRemoteProjectButton
  - Single-clicking a missing tool row in `project_tools_list` selects it and enables Remove Tool and Change Version without emitting `tool_view_requested` or navigating away
  - Double-clicking (`item_activated`) a missing tool row in `project_tools_list` emits `tool_view_requested` to navigate to the Tools page
  - Clicking "Launch Selected Tool" with a missing tool selected emits `tool_view_requested` to guide the user to download it, updating the status label rather than attempting execution
  - Single-clicking a project in `projects_list` selects the project, updates Tab 1 title to the stack name, enables action buttons, and keeps `current_tab == 0` (Project Library)
  - Double-clicking (`item_activated`) a project in `projects_list` selects the project and switches `current_tab` to 1 (Project Details)
  - Clicking "Open Project" button switches `current_tab` to 1 (Project Details)
  - Open Project and Remove Project buttons are disabled initially when library is empty, enabled on project addition, and disabled when library becomes empty
  - `CustomItemList` emits `item_selected` on single-click and `item_activated` on double-click
  - Path normalization across project list items, item tooltips, Project Explorer title header, and New Project dialog instructions
  - Status bar severity color modulation: verifies `_update_status` modulates font color across ready (green), warning (amber), error (red), and neutral states while preserving status text
  - Offline status pill badge styling: verifies `_update_offline_status` renders styled pill badges with state-specific backgrounds, borders, text colors, and 10px rounded corners across unknown, disabled, enabled, and forced states
  - Tool summarization with canonical names and overflow: verifies `_summarize_tools` maps tool IDs to canonical display names via `ToolCategoryMapper` and formats overflow counts (e.g. `+1 more`, `+2 more`)
  - Project cards rendered in CustomItemList: verifies `ProjectsController` populates `CustomItemList` with structured cards, canonical tool badges, normalized paths, and active selection styling
  - Empty library state when zero projects: verifies that zero tracked projects hides `ProjectsList`, displays `EmptyLibraryState` with "No Projects Tracked", and shows onboarding action buttons (New Project, Add Local Project, Add Remote Project)
  - Search filtering by stack name, path, and tool: verifies case-insensitive filtering matching stack names, directory paths, tool IDs, display names, and tool versions, as well as list restoration on clearing query
  - Filtered selection and data loading: verifies index mapping between filtered UI card positions and `registry_manager.tracked_projects` so selecting or double-clicking a filtered project loads and activates the correct project
  - Empty state on zero search results and clear action: verifies empty state presentation with "No Projects Match Filter" when a query matches zero projects, and list restoration via the Clear Filter button
  - Empty state transitions on project addition: verifies that adding a project transitions from the empty state view to a populated projects list
  - Toolchain section header and list icons: verifies ToolchainHeaderLabel presence in main.tscn, 20x20 uniform icon sizing on project_tools_list, tool icon assignment, and explicit status labels/tooltips
  - Nested sub-tabs and explorer label truncation (`_test_project_details_subtabs_and_explorer_label`): verifies `ProjectDetailsTabs` `TabContainer` presence directly beneath `ProjectsStatusBar`, verifies 3 sub-tabs in order (`Toolchain`, `Explorer`, `Policy`), confirms `ProjectToolsList` and `ProjectExplorerTree` have vertical expansion flags (`size_flags_vertical = Control.SIZE_EXPAND_FILL`), verifies `ExplorerLabel` ellipsis clipping properties (`clip_text` and `text_overrun_behavior = 3`), and confirms `PrimaryButton` theme variation and horizontal expansion across `LaunchButton`, `ExplorerLaunchButton`, and `SealButton`
  - Contextual launch button states and transitions: verifies dynamic prompt text ("Select a Tool to Launch"), toolchain selection formatting ("Launch <Tool> <Version>"), explorer selection formatting ("Open <filename> in <Tool>"), double-click activation, empty-click deselection, tab transitions between Toolchain and Explorer, and launch state resets
  - Offline policy toggles and persistence: verifies that offline policy toggles in Project Details initialize disabled, activate and reflect project config on selection, synchronize status label with normalized path, emit `project_selection_changed` and `offline_state_changed`, persist `offline_mode` and `force_offline` updates to `ogs_config.json` on disk, reset on project removal, and restore toggle states on project reload
  - Force offline lifecycle and toolchain isolation (`_test_force_offline_lifecycle_and_tools_isolation`): verifies that toggling `force_offline` ON populates `<project_dir>/ogs_tools/<id>_<version>/` from Central Library using `ProjectSealToolCopier.copy_tools_to_project()`, toggling `force_offline` OFF removes `<project_dir>/ogs_tools/` while strictly preserving developer files in `<project_dir>/tools/custom_script.py`, and `_is_tool_installed` blocks fallback to Central Library when `force_offline` is true
  - Compact confirmation and creation dialog layouts: verifies compact 420x150 dimensions and 16px horizontal / 12px vertical internal content margins for NewProjectDialog, RemoveProjectDialog, and NewFileDialog
  - Input validation and empty-input guards: verifies that NewProjectDialog and NewFileDialog disable confirm buttons on empty or whitespace input and enable upon typing valid names
  - New file instruction previews: verifies that NewFileDialog dynamically updates its instruction label with target subdirectories and inferred file extensions based on active explorer selection or project toolchain
  - Add Tool dialog presentation, icons, status tags, and button sizing: verifies 20x20 uniform icon rendering on `add_tool_option_list`, tool icon caching and attachment, installation status tags (`✓ Installed` vs `⬇ Available for Download`), presence-checking tooltips, unknown tool fallback with null icon, selection/confirmation compatibility, and balanced confirmation (180x36) and cancel (100x36) button sizing across both Add Tool and Change Version dialog flows

- **[tests/custom_item_list_tests.gd](tests/custom_item_list_tests.gd)** - Validates `CustomItemList` structured project cards, visual hierarchy, badge formatting, selection styling, and backward compatibility (6 tests).
  - Dedicated card surface with distinct background (`Color(0.14, 0.16, 0.20)`) and 1px border (`Color(0.22, 0.26, 0.32)`)
  - Elevated selected card state with cyan accent 2px border (`Color(0.35, 0.68, 0.95)`) and background (`Color(0.18, 0.22, 0.28)`)
  - Visual hierarchy: 16px high-contrast title, canonical tool badge pills with overflow (+N more), and 12px muted path
  - Hover, hover_pressed, focus, and disabled stylebox configurations
  - Disabled state contrast modulation (dimmed alpha on title and path labels) and restore on enable
  - Memory safety, `clear()` cleanup, and single-click (`item_selected`) / double-click (`item_activated`) signals
  - API backward compatibility for `add_item(text)`, `item_count`, `select(index)`, tooltips, and getters

- **[tests/projects_page_indicators_tests.gd](tests/projects_page_indicators_tests.gd)** - Tests tool availability indicators, section header, and tool icons in Projects page.
  - Tool items populated with ID and version
  - Tool availability tracking (_tool_availability dictionary)
  - ToolchainHeaderLabel in main.tscn hierarchy directly above ProjectToolsList with 18px cyan accent styling
  - Fixed 20x20 icon sizing configured on ProjectToolsList
  - Tool icon mapping from res://Images/tools/ and case-insensitive lookup with graceful fallback for unknown tools
  - Explicit status labels (✓ Installed, ⚠️ Missing (Available in Tools), ❌ Unavailable in Repository) and detailed status tooltips in ProjectToolsList
  - Double-click and launch signal emission for tool navigation on missing tools
  - Signal integration with ToolsController for availability checking
  - Status bar indicators integration: verifies warning severity modulation on missing tool guidance and pill badge initialization on offline status label

- **[tests/main_scene_tests.gd](tests/main_scene_tests.gd)** - Smoke tests for the main launcher scene.
  - main.tscn loads without errors
  - All page nodes exist (Projects, Engine, Tools, Settings)
  - Add Local Project / Add Remote Project / New Project buttons and Projects list exist
  - Compact horizontal status bar container (`ProjectsStatusBar` PanelContainer with inner HBoxContainer, 6px rounded corners, 12px horizontal margins, expanding status label, and pill badge offline status label)
  - Settings page Projects folder controls (label, path line edit, browse button, reset button) exist and wire properly
  - Primary projects root browse dialog is queued for free when closed or canceled without selection
  - Tool action rows include Add Tool, Remove Tool, Launch Selected Tool, Remove Project, and Seal for Delivery (with LaunchButton in Toolchain, ExplorerLaunchButton in Explorer, SealButton in Policy, and OpenProjectButton and RemoveButton in ProjectActionRow under Project Library)
  - OpenProjectButton exists with minimum size Vector2(140, 32), starts disabled, and wires properly in UIDeps
  - `installed_code_tools` and `download_code_tools` node bindings are wired
  - AddRemoteProjectButton wired to UIDeps and toggles disabled state and descriptive tooltip on offline state change
  - Uniform content margins (20px horizontal, 16px vertical) on `AppLayout/Content` in both scene definition and runtime
  - Standard typographic hierarchy across page titles (24px), section headers (18px cyan accent Color(0.45, 0.8, 1.0)), form labels/body (16px), and secondary/metadata labels (13px muted Color(0.65, 0.70, 0.78))
  - Runtime theme application in `_apply_global_theme()` persists content margins and font sizes during scene readiness
  - PageProjects hierarchy and controls separation (`_test_page_projects_hierarchy_and_separation`): verifies `ProjectsTabs` sits directly below `ProjectsTitle`, `ProjectsControls` is first child of `Project Library` (above search edit), `ProjectsStatusBar` is first child of `Project Details` (above `ProjectDetailsTabs`), `ProjectDetailsTabs` contains exactly three sub-tabs (`Toolchain`, `Explorer`, `Policy`), confirms removal of legacy `VSplitContainer` and `ProjectDetailsActionRow`, verifies `ProjectActionRow` contains only `OpenProjectButton` and `RemoveButton`, and verifies `LaunchButton`, `ExplorerLaunchButton`, and `SealButton` have `SIZE_EXPAND_FILL` horizontal sizing
  - Sidebar container structure (minimum width >= 200px, 1px right border Color(0.22, 0.25, 0.30), dark background Color(0.09, 0.10, 0.13), 12px horizontal and 16px vertical padding)
  - Sidebar Brand Header containing 32x32 logo (res://Images/logo.png), "OGS Launcher" title, and HSeparator divider
  - Sidebar Footer containing expanding vertical spacer, footer container, status indicator, and launcher version label
  - Sidebar live interaction verifying startup active highlight on Projects, navigation switching to Tools, and footer connectivity sync
  - Semantic Button theme variations (`PrimaryButton`, `SecondaryButton`, `DangerButton`) defined on `global_theme` with matching background colors, borders, and focus rings
  - CheckButton stylebox overrides defined on `global_theme` using `StyleBoxEmpty` and hover styling, replacing solid Button stylebox inheritance
  - Target buttons across Projects, Tools, and Settings pages in `main.tscn` configured with appropriate `PrimaryButton`, `SecondaryButton`, and `DangerButton` theme variations (including `ExplorerLaunchButton`)
  - Normalized path separators verified in Settings page Primary Projects Folder placeholder text and Project Details Project Offline Policy status label
  - Project offline policy controls verified under Project Details `Policy` sub-tab (`ProjectDetailsTabs/Policy`, `ProjectOfflineModeCheckButton`, `ProjectForceOfflineCheckButton`, helper labels referencing `ogs_tools/`, and normalized path status label) and verified absent from PageSettings
  - Redesigned `PageSettings` section cards: `ProjectsCard` and `MirrorCard` `PanelContainer` elements with `StyleBoxFlat_settings_card`, 6px corner radii, and 16px internal padding
  - Unwired `CheckUpdatesButton` and orphaned `NetworkLabel` verified removed from `PageSettings`
  - Form label uniform minimum widths: `ProjectsRootLabel`, `MirrorRootLabel`, and `MirrorRepoLabel` verified with `custom_minimum_size.x >= 195.0` to eliminate ragged offsets and ensure aligned inputs
  - Clear buttons enabled (`clear_button_enabled = true`) across `ProjectsRootPath`, `MirrorRootPath`, and `MirrorRepoPath` LineEdit controls
  - Network UI offline state test updated to verify `MirrorRepoClearButton` (and `AddRemoteProjectButton`) disabled state and descriptive tooltip when offline mode is active
  - Startup tools catalog and connectivity lifecycle (`_test_startup_tools_and_connectivity_lifecycle`): verifies initiating connectivity check and tool refresh at startup, immediate sidebar status update to "● Online" on Projects page without requiring navigation, catalog data preservation on page change, and safe disposal of in-flight `HTTPRequest` nodes on application close
  - Cross-platform config and library root resolution (`_test_config_and_library_root_resolution`): verifies `_resolve_ogs_root_path()` resolves `$HOME/.config/ogs-launcher` on Linux (falling back to `user_data_dir/OGS`) and `%LOCALAPPDATA%/OGS` on Windows, and verifies `_resolve_library_root_path()` aligns with `PathResolver.get_library_root()` (`library` on Linux, `Library` on Windows)

- **[tests/tools_page_scene_tests.gd](tests/tools_page_scene_tests.gd)** - Scene tests for Tools page UI.
  - Tools/Download tab nodes exist
  - CodeSection and CodeTools containers exist in both Installed and Download tabs
  - MarginContainer padding (14px right margin) prevents scrollbar overlap on Installed and Download tabs
  - Tool cards configure compact 68px minimum height and 14px horizontal separation
  - Vertical centering flags (`Control.SIZE_SHRINK_CENTER`) applied to tool icons, label containers, and action buttons
  - Action buttons standardize to 115x36 minimum dimensions across all states
  - Online/offline status label updates
  - Download button disablement during active download
  - Tool cards assign dynamic theme variations: `PrimaryButton` for download buttons, `DangerButton` for installed tool removal buttons, and `SecondaryButton` for active download cancel buttons
  - Installed tab empty-state nodes: verifies `InstalledEmptyState` container, `InstalledEmptyTitle` ("No Tools Installed Yet"), `InstalledEmptyDescription` (mentioning Central Library), and `BrowseAvailableToolsButton` (`PrimaryButton` variation) exist in `main.tscn`
  - Dynamic category collapse and empty state integration: verifies that populating tools with 0 installed tools shows `InstalledEmptyState`, hides `InstalledContent`, and hides all empty category sections and dividers in `main.tscn`
  - Central Library footer layout and safety: verifies that `LibraryFooter` panel container exists under Installed tab in `main.tscn`, displays the resolved Central Library path, displays the disk management warning text, contains no clickable buttons or links, and remains visible across empty and populated tool states
  - RemoveToolDialog compact layout and status visibility: verifies compact 420x150 sizing, 16px horizontal / 12px vertical content margins, and proper visibility transitions keeping status text and progress bar hidden until removal is actively underway or fails
  - DownloadDialogController layout and styling: verifies MarginContainer wrapping with 16px horizontal and 12px vertical padding, 12px VBoxContainer separation, progress bar dimensions (360x18), single authoritative status text (`show_percentage = false`), and custom StyleBoxFlat background (#1A1D24, 1px border #2A2F3A, 6px corner radius) and fill (#3B82F6, 6px corner radius)

- **[tests/project_explorer_tests.gd](tests/project_explorer_tests.gd)** - Validates ProjectExplorer directory filtering, pruning, selection, tool icon rendering, stack-aware VSCodium mappings, and double-click activation (916 total passed tests across runner suites).
  - Non-relevant and empty folders excluded from tree
  - Direct tool folders (gimp, blender, krita, audacity, godot, game) and ancestor folders retained even when empty
  - Launchable files displayed while non-launchable files (.png, etc.) omitted
  - Dot-prefixed directories (.git, .godot, .worktrees, .github) skipped during traversal
  - Projects with zero launchable files and zero tool folders display root item only
  - TreeItem selection signals, folder/file tool inference, and context menu initialization
  - Launchable files (project.godot, .xcf, .blend, .kra, .aup3) receive corresponding tool icons with max width 20px
  - Direct tool folders (gimp, blender, krita, audacity, godot, game) receive corresponding tool icons with max width 20px
  - Container folders (project root, intermediate folders like assets, 2D, 3D, Audio, and nested subfolders) maintain null icons
  - Icon caching in ProjectExplorer verifies texture instance reuse and missing tool handling
  - Stack-aware text and script file display: when VSCodium is in the stack, all mapped extensions (gd, cs, gdshader, shader, txt, md, csv, json, yaml, yml, toml, py) appear with the VSCodium icon and emit vscodium on selection
  - Exclusion of project-local ogs_tools/ directory while displaying user-authored tools/ folder (and script.py) when VSCodium is in stack
  - Strict metadata exclusion: internal launcher and engine metadata files (ogs_stack.json, ogs_config.json, ogs_metadata.json, .import, .uid, .cfg, .tres, .tscn) remain hidden even when .json is supported
  - Godot-only pruning: text and script files are pruned when VSCodium is not in the project stack
  - Double-click activation: double-clicking a file emits file_activated signal while double-clicking a folder toggles collapse
  - Stack fallback: when active tool IDs are omitted in load_project, reads tool IDs from project ogs_stack.json
  - Case-sensitive context menu path containment (`_test_context_menu_case_sensitive_containment`): verifies `_on_context_menu_id_pressed()` uses `PathUtils.is_path_under_root()` to reject mismatched-case paths on Linux while preserving Windows case-insensitive containment and URI/relative-path/empty-root guards

### Startup Tests (Initialization Verification)

- **[tests/startup_tests.gd](tests/startup_tests.gd)** - Verifies launcher initialization without errors (5 tests).
  - Main scene loads and instantiates successfully
  - All required UI nodes exist and are accessible (23 critical nodes including Projects toolbar AddRemoteProjectButton and Settings page Projects folder controls)
  - Controller classes (`ProjectsController`, `SealController`, `LayoutController`, `OnboardingWizard`) instantiate cleanly
  - Script validation: `main.gd` is properly formed and instantiable
  - `McpInteractionServer` autoload registration in `project.godot`, `autoloads/mcp_interaction_server.gd` instantiation, and `mcp_client.py` presence

### Agentic Visual QA (MCP Bridge)

In addition to headless unit and scene tests, OGS Launcher includes a debug-only runtime inspection bridge (`McpInteractionServer` at [`autoloads/mcp_interaction_server.gd`](../autoloads/mcp_interaction_server.gd) and [`mcp_client.py`](../mcp_client.py)) listening on `127.0.0.1:9090` (configurable via `GODOT_MCP_PORT`). It is automatically disabled in non-debug release exports and headless test runs.

Whenever modifying UI scenes (`main.tscn`, `scenes/*.tscn`), layouts, dialogs, icons, or visual controllers, use the MCP bridge (via `mcp_client.py` or the `godot-bridge` MCP server tools; see [`.agents/skills/mcp-visual-qa/SKILL.md`](../.agents/skills/mcp-visual-qa/SKILL.md)) to verify the application is visually working right:

```powershell
# 1. Stop any stale Godot processes holding port 9090
Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue

# 2. Launch OGS Launcher in the background (e.g. godot or godot --path .worktrees/issue-<number>)

# 3. Query and capture screenshots via mcp_client.py
python mcp_client.py ping
python mcp_client.py screenshot
python mcp_client.py get_ui_elements
python mcp_client.py get_scene_tree

# 4. Inspect screenshot.png to confirm clean layout without clipping or overlap

# 5. Terminate the background Godot process to release port 9090 and Windows file locks, and clean up temporary screenshots
Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue
Get-ChildItem -Path screenshot*, agent_screenshot* -ErrorAction SilentlyContinue | Remove-Item -Force
```

## Test Structure

Each test suite:
1. Extends `RefCounted`
2. Has a `class_name` for registration
3. Implements `run() -> Dictionary` returning `{"passed": int, "failed": int, "failures": Array[String]}`
4. Uses `_expect(condition, message, results)` helper for assertions

### Example Unit Test

```gdscript
extends RefCounted
class_name MyFeatureTests

func run() -> Dictionary:
    var results := {"passed": 0, "failed": 0, "failures": []}
    _test_valid_input(results)
    _test_invalid_input(results)
    return results

func _expect(condition: bool, message: String, results: Dictionary) -> void:
    if condition:
        results["passed"] += 1
    else:
        results["failed"] += 1
        results["failures"].append(message)

func _test_valid_input(results: Dictionary) -> void:
    var config = MyFeature.load("valid_data")
    _expect(config.is_valid(), "valid data should pass", results)
```

### Example Scene Test

```gdscript
extends RefCounted
class_name MyControllerSceneTests

func run() -> Dictionary:
    var results := {"passed": 0, "failed": 0, "failures": []}
    _test_ui_interaction(results)
    return results

func _test_ui_interaction(results: Dictionary) -> void:
    var controller = MyController.new()
    var label = Label.new()
    controller.setup(label)
    controller.do_something()
    _expect(label.text == "Expected", "label should update", results)
    label.free()  # Clean up to avoid leaks
```

## Adding New Tests

### 1. Create Test File

Create a new test file in `tests/` with `class_name`:

```gdscript
extends RefCounted
class_name MyNewTests
```

### 2. Register in Test Runner

Add to [tests/test_runner.gd](tests/test_runner.gd):

```gdscript
var my_new_tests = load("res://tests/my_new_tests.gd")
if my_new_tests:
    test_suites.append(my_new_tests.new())
```

### 3. Run and Verify

```bash
godot --headless --script res://tests/test_runner.gd
```

## Best Practices

### General
- Write tests alongside new features (don't defer testing)
- Keep tests focused: one assertion per test method when possible
- Use descriptive test method names (`_test_empty_path_shows_error` over `_test_1`)

### Unit Tests
- Test both valid and invalid inputs
- Verify error codes/messages explicitly
- Avoid file I/O when possible (use in-memory data)

### Scene Tests
- Always free created UI nodes to avoid resource leaks
- Test user-facing behaviors, not internal implementation
- Use sample data from `samples/` when testing file loading

### Cleanup
- Free all created nodes in scene tests
- Delete temporary files created during tests
- Avoid leaving state that could affect subsequent tests

## Continuous Integration

Continuous integration is orchestrated via GitHub Actions (`.github/workflows/ci.yml`) across two parallel jobs (`windows-latest` and `ubuntu-latest`).

### Triggers & Verification Gates
- **Pre-Merge PR Verification (`workflow_dispatch`):** Rather than triggering automatically on every pull request push or documentation commit, CI is manually dispatched by the `pr_reviewer` agent against `<headRefName>` once all review updates and documentation commits are staged. The PR review protocol strictly gates merge approval on CI exit status 0 (`gh workflow run ci.yml --ref <headRefName>`, `gh run watch <run_id> --exit-status`).
- **Main Branch Validation (`push`):** Pushes and merges targeting `main` automatically run CI to ensure post-merge branch integrity.

### Windows x64 Job (`test-and-package-smoke`)
1. **Tooling Cache & Installation:** Installs and caches Godot 4.7.2 Stable (`Godot_v4.7.2-stable_win64_console.exe`), Windows export templates, and `rcedit-x64.exe` (v2.0.0).
2. **Headless Editor Import:** Executes `godot --headless --editor --quit` to register class names, resources, and UID metadata.
3. **Headless Test Suite:** Runs the full 38-suite headless test runner (`godot --headless -s res://tests/test_runner.gd`, exit code 0 = pass).
4. **Packaging Smoke Check:** Runs `build_release_package.ps1` with `-Version 0.0.0-ci -SkipTests -SkipZip` to verify Windows executable export and deterministic `rcedit` icon/metadata stamping.
5. **Metadata Verification:** Inspects exported `OGS-Launcher.exe` file version info (`FileVersion`, `ProductVersion`, `CompanyName`, `ProductName`, `FileDescription`) using PowerShell `(Get-Item $exe).VersionInfo`.

### Linux x64 Job (`test-and-package-smoke-linux`)
1. **Tooling Cache & Installation:** Installs and caches Godot 4.7.2 Stable (`Godot_v4.7.2-stable_linux.x86_64`) and Linux export templates into `~/.local/share/godot/export_templates/4.7.2.stable/`.
2. **Headless Editor Import:** Executes `godot --headless --editor --quit`.
3. **Headless Test Suite:** Runs the full 38-suite headless test runner (`godot --headless -s res://tests/test_runner.gd`) natively on `ubuntu-latest`.
4. **Packaging Smoke Check:** Runs `bash ./scripts/release/build_release_package.sh --version 0.0.0-ci --skip-tests` to produce `OGS-Launcher-linux-x86_64-0.0.0-ci.tar.gz` and `.tar.gz.sha256`.
5. **Archive & Checksum Verification:** Verifies `0755` executable permissions on `OGS-Launcher.x86_64` via `test -x` and `tar -tzvf`, and verifies SHA-256 integrity via `sha256sum -c`.

## Troubleshooting

### Tests Hang or Don't Complete

- Check for infinite loops in test logic
- Ensure all UI nodes are freed (resource leaks can cause hangs)
- Run with `--verbose` to see detailed output

### "Class not found" Errors

- Ensure `class_name` is declared in the source file
- Add preload statements in `test_runner.gd` if needed
- Open the project in Godot editor once to register classes

### Resource Leak Warnings

Scene tests must free all created nodes:

```gdscript
func _test_something(results: Dictionary) -> void:
    var label = Label.new()
    # ... test logic ...
    label.free()  # Critical: always free
```

## Coverage Goals

Target coverage for all new features:
- **Business logic** → 100% unit test coverage
- **UI controllers** → Scene tests for critical user flows
- **Utilities** → Unit tests for edge cases and error handling

---

Last updated: **December 14, 2026**
