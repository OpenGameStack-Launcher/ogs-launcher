# OGS Tool Catalog

## Overview

This document records the **Tool Catalog** - the authoritative list of tools available for download through the OGS Launcher. The catalog is hosted in the [ogs-frozen-stacks](https://github.com/OpenGameStack-Launcher/ogs-frozen-stacks) GitHub repository and distributed via a `repository.json` manifest.

**Important Terminology:**
- **Tool Catalog** = The remote `repository.json` listing available tools (what this document describes)
- **Frozen Stack** = A per-project `ogs_stack.json` specifying version-pinned tools (see [Design_Doc.md](Design_Doc.md#terminology--architecture))

## Tool Catalog Contents

The catalog lists every tool **version** available for download; a project's
`ogs_stack.json` pins exactly one version per tool. The catalog currently offers:

- **Godot Engine:** 4.3 (v1.0, stable, hardened build), 4.7.2 (v2.0, stable, hardened build)
- **Blender:** 4.5.7 (v1.0, stable), 5.2 (v2.0, stable)
- **Krita:** 5.2.15 (v1.0, stable), 5.3.3 (v2.0, stable)
- **Audacity:** 3.7.7 (v1.0, stable), 3.7.8 (v2.0, stable)
- **GIMP:** 3.2.4 (v2.0, stable) - added in the v2.0 catalog update
- **PortableGit:** 2.56.0.4 (v3.0, stable) - added in the v3.0 catalog update under the "Code" category
- **VSCodium:** 1.143.17232 (v3.0, stable) - added in the v3.0 catalog update under the "Code" category

> The **OGS Launcher application itself** is built with Godot 4.7.2 - see
> [copilot-instructions.md](../.github/copilot-instructions.md). That is
> independent of which Godot version(s) a *project* chooses to freeze via
> `ogs_stack.json`; both 4.3 and 4.7.2 remain available to end users.

## Remote Repository

- **Repository:** https://github.com/OpenGameStack-Launcher/ogs-frozen-stacks
- **Release Tags:** v1.0 (original four tools), v2.0 (adds GIMP and newer tool versions), v3.0 (adds PortableGit and VSCodium in the Code category)
- **Manifest URL:** https://raw.githubusercontent.com/OpenGameStack-Launcher/ogs-frozen-stacks/main/repository.json

## Code Tool Integration and Portable Wiring

In Frozen Stacks v3.0, code editing and version control tools operate with specialized portable semantics across Windows and Linux:
- **Project-Rooted Portable Git Launch:**
  - **Windows:** Launching Git runs `git-bash.exe` with `--cd=<project_dir>` so the terminal opens directly at the project root directory.
  - **Linux:** Launching `dugite-native` Portable Git (`bin/git`) detects an installed system terminal emulator in preference order (`x-terminal-emulator`, `gnome-terminal`, `kgx`, `konsole`, `xfce4-terminal`, `xterm`) and spawns an interactive shell rooted at `<project_dir>` with the portable Git `bin/` directory prepended to `PATH`. If no supported terminal emulator is installed, `ToolLauncher.launch()` returns a descriptive `LaunchError.TOOL_NOT_FOUND` failure without spawning a missing binary.
- **Workspace-Rooted VSCodium:** Launching VSCodium passes the project directory as the workspace folder, with optional target file support. On Linux (including Ubuntu 26.04 LTS), `ToolLauncher` automatically prepends `--no-sandbox` to avoid Electron AppArmor unprivileged user-namespace crashes on portable installations.
- **Automatic Portable Git Detection in VSCodium:** When a project includes both VSCodium and Git in `ogs_stack.json`, launching VSCodium checks project-local `ogs_tools/` first (selecting the CLI binary `bin/git` on Linux or `cmd/git.exe` on Windows, never `git-bash.exe`), then falls back to `LibraryManager.resolve_git_executable()`. If found, the launcher automatically injects or updates `git.path` (`<git_tool_dir>/bin/git` on Linux, `<git_tool_dir>/cmd/git.exe` on Windows) and `git.enabled: true` in `<project_dir>/.vscode/settings.json`, preserving existing user settings.
- **Air-Gap Telemetry Suppression:** When offline enforcement is active, launching VSCodium automatically appends `--disable-telemetry` to suppress outbound telemetry.
- **Scaffolding Semantics:** Code category tools operate directly on project code and root directories, skipping the creation of empty `assets/Code/` folders during tool addition.

## How It Works

1. **Configuration & Library Root Alignment:** OGS Launcher stores configuration flags (`ogs_wizard_complete.txt`, `ogs_launcher_settings.json`, logs) and the Central Library under `%LOCALAPPDATA%/OGS` (`%LOCALAPPDATA%/OGS/Library`) on Windows, and under `$HOME/.config/ogs-launcher` (`$HOME/.config/ogs-launcher/library`) on Linux/Unix (falling back to Godot's `user_data_dir/OGS` when `HOME` is unset), matching `PathResolver` and `MirrorPathResolver`.
2. **Discovery & Host-OS Filtering:** The Launcher fetches `repository.json` from the remote URL on startup (with offline fallback) and filters entries via `MirrorRepository.get_tools_for_platform()` (`win64` on Windows, `linux-x86_64` on Linux, `macos` on macOS). Users only see tool cards matching their active host OS without duplicate entries across Dual-OS manifests.
3. **Hydration:** When a user downloads a tool (or hydrates from a local air-gapped mirror), the Launcher:
   - Resolves the matching host-platform entry via `MirrorRepository.get_tool_entry()` (preferring explicit `platform` matches while preserving schema v1 legacy fallback)
   - Stages the archive preserving its real suffix (`.zip`, `.tar.gz`, `.tgz`, `.tar.xz`, or `.AppImage`)
   - Verifies the SHA-256 hash matches the manifest entry
   - Extracts the tool via `ToolExtractor` to the Central Library (`%LOCALAPPDATA%/OGS/Library/[tool_id]/[version]/` on Windows, `~/.config/ogs-launcher/library/[tool_id]/[version]/` on Linux/macOS):
     - `.zip` archives on all platforms (automatically restoring `0755` Unix executable permissions on Linux for standalone binaries and launch scripts in `target_dir` and `target_dir/bin/`)
     - `.tar.gz`, `.tgz`, and `.tar.xz` tarballs on Linux via `/bin/tar` after pre-extraction entry security inspection, using `--no-same-owner` and automatic `--strip-components` stripping for single-root wrapper directories
     - `.AppImage` bundles on Linux via install-time `--appimage-extract` inside an isolated staging directory under `target_dir`, flattening `squashfs-root/` so `AppRun` resides directly at `[LIBRARY_ROOT]/[tool_id]/[version]/AppRun` (`0755`) without requiring runtime `libfuse2` on Ubuntu 26.04 LTS
   - Writes `ogs_metadata.json` (`{"executable_path": ...}`) into the extracted tool directory across both local mirror (`MirrorHydrator`) and remote repository (`RemoteMirrorHydrator`) hydration for portable executable resolution
4. **Executable Discovery & Pre-Launch Guards:** When launching a tool from `ogs_tools/` or the Central Library, `ToolLauncher` validates `ogs_metadata.json` `executable_path` values with `PathUtils.is_path_under_root()` (case-sensitive on Linux/Unix, case-insensitive on Windows), falls back to heuristic discovery (`AppRun` for unpacked Linux AppImages such as Krita, GIMP, and Audacity, plus `bin/gimp` and `gimp`), and runs `ensure_unix_execute_permission()` before process spawn to restore owner-execute bits on Linux/Unix if missing.
5. **Project Usage:** Projects reference these tools via their `ogs_stack.json` manifests, creating a "frozen stack" for that specific project.

## Maintenance Notes

- Tool versions are pinned to ensure reproducibility in air-gapped environments.
- Updates to the catalog should be reviewed and tested before publishing a new `repository.json`.
- Each tool entry must include a SHA-256 hash for integrity verification.
- For local/offline distribution, the same `repository.json` schema is used with local mirror paths.

## See Also

- [MIRROR_SCHEMA.md](MIRROR_SCHEMA.md) - Schema documentation for `repository.json`
- [Design_Doc.md](Design_Doc.md#terminology--architecture) - Full architecture explanation

Last updated: December 14, 2026
