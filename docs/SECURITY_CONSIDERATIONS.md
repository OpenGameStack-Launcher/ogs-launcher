# Security Considerations

This document lists recurring security pitfalls and checks for contributors. Use it as a checklist when changing launcher behavior, manifest handling, or any network-related features.

## Trust Boundaries

- Treat `ogs_stack.json` and `ogs_config.json` as untrusted input.
- Do not execute binaries from untrusted or unexpected locations.
- Avoid writing project paths or sensitive data to shared user storage without explicit need.

## Manifest and Tool Execution

- Enforce project-relative tool paths by default.
- Normalize resolved paths and verify they remain under the project root.
- Require SHA-256 verification when checksums are present.
- Reject unknown tools unless explicitly approved by the user.

## Network Access

- All launcher network access must go through SocketBlocker.
- Default to offline-safe behavior; require explicit enablement for network access.
- Use allowlists for hostnames and ports; log outbound attempts for auditability.

## Offline Enforcement Scope

- Offline enforcement targets launcher/editor tooling only.
- Do not modify project runtime networking; exported applications may require internal network access.

## Tool Config Injection

- Keep overrides tool-scoped and reversible.
- Avoid modifying project assets or runtime configuration.
- Prefer best-effort overrides and document any limitations.

## Data Handling

- Minimize storage of local paths in shared locations; prefer hashed project identifiers.
- Avoid storing credentials; never write secrets to disk.

## Remote Git Cloning and CLI Hardening

- Air-Gap Enforcement: Verify `OfflineEnforcer.is_offline()` before initiating any Git network invocation; block operations immediately when offline.
- Git Argument Injection Defenses: Never pass unsanitized user-supplied URLs directly to Git CLI commands without leading dash/hyphen validation (`begins_with("-")`) and delimiter protection (`--` argument separator before repo URL and target directory).
- Git Protocol Restrictions: Explicitly pass security configuration flags on every Git execution:
  - `-c protocol.ext.allow=never`: Disables custom protocol helpers that can execute arbitrary commands (`ext::`).
  - `-c protocol.file.allow=never`: Prevents cloning local filesystem paths via Git protocol smuggling.
- Symlink and Hook Hardening: Enforce `-c core.symlinks=false` and `-c core.fsmonitor=false` to mitigate repository checkout vulnerabilities such as symlink path traversal and malicious hook execution (CVE-2024-32002).
- Two-Phase Pre-Checkout Manifest Verification: For remote repositories containing heavy binary assets, perform a blobless, no-checkout clone (`--filter=blob:none --no-checkout`) followed by `git show HEAD:ogs_stack.json` inspection. Validate `ogs_stack.json` using `StackManifest` before hydrating working tree files, aborting and purging if the manifest is invalid or missing.
- Defensive Directory Deletion Bounds: Guard all folder purges (on cancellation or failure) with `PathUtils.is_path_under_root(target_dir, dest_root)` to prevent accidental directory traversal or unintended deletions outside the configured projects directory.
- Credential and Path Redaction: Never log user passwords, Personal Access Tokens, or raw filesystem home directories. Route all operational logging through `OgsLogger` which automatically redacts sensitive paths.

## Tool Archive Extraction Hardening

- Pre-Extraction Tarball Inspection: Before unpacking `.tar.gz`, `.tgz`, or `.tar.xz` archives via `/bin/tar`, `ToolExtractor.inspect_and_validate_tar_listing()` parses `/bin/tar -tvf` output and validates every entry before writing any files to `target_dir`.
- Path Traversal and Entry Type Filtering: Rejects empty paths, leading `/` or `\` absolute paths, Windows drive colons (`:`), `..` traversal segments, and disallowed tar entry types (`b`, `c`, `p`, `s`, `D`; only regular files `-`, directories `d`, symlinks `l`, and hardlinks `h` are permitted).
- Symlink and Hardlink Containment: Validates every tar symlink (`l`) and hardlink (`h`) target resolves within `target_dir` according to `PathUtils.is_path_under_root()`, including post-`--strip-components` bounds checks.
- Ownership Normalization: Extracts validated tarballs with `--no-same-owner` so archive UID/GID metadata cannot alter file ownership in user-scoped Central Library directories.
- Isolated `.AppImage` Staging: Copies `.AppImage` bundles into a unique `.ogs_appimage_staging_*` directory inside `target_dir` (guarded by `PathUtils.is_path_under_root()`), sets `0755` permissions on the staged binary, executes `--appimage-extract` inside the staging directory, validates `squashfs-root/` containment before flattening into `target_dir`, and runs symlink-safe recursive cleanup (`_remove_dir_recursive_no_symlink_follow()`) on success, failure, or cancellation.
- Zip-Slip and Identifier Validation: Enforces `PathUtils.is_path_under_root()` and `_is_safe_zip_path()` for `.zip` archives and rejects path separators or `..` in `tool_id` and `version`.
- Redacted Extraction Logging: Emits extraction lifecycle events through `OgsLogger` using redacted path keys (`local_path`, `system_path`) and non-identifying metadata (`tool_id`, `version`, `archive_format`, `file_count`).

## Seal for Delivery Hardening

- Symlink Containment Validation: During `ProjectSealToolCopier` tool copying, `_resolve_and_validate_symlink()` rejects empty targets, disallowed prefixes (drive colons `:` or leading `\`), absolute targets outside the source tool root, and relative `..` traversals that escape (or exit and re-enter) the source or destination tool roots per `PathUtils.is_path_under_root()`.
- Normalized Relative Symlink Recreation: Validated symlinks are normalized and recreated at the destination using relative paths via `DirAccess.create_link()`, preventing host-specific absolute references and avoiding redundant library duplication inside `ogs_tools/`.
- Symlink-Safe Rollback & Cleanup: `ProjectSealer._remove_dir_recursive()`, `ProjectSealer._rollback()`, and `ProjectSealToolCopier._remove_dir_recursive_no_symlink_follow()` check `DirAccess.is_link()` before `DirAccess.current_is_dir()` (including on the target root path itself), unlinking symlinks directly with `DirAccess.remove_absolute()` so directory symlinks are never traversed during cleanup.
- Linux Archive Command Injection & Partial Cleanup Guards: `ProjectSealArchiver._package_tar_gz()` rejects archive or project paths starting with `-` before invoking `/bin/tar -czf <archive_path> -C <project_path> .`, terminates spawned processes on cooperative cancellation, and deletes partial `.tar.gz` or `.zip` artifacts on failure or cancellation.
- Redacted Sealing Telemetry: `ProjectSealToolCopier`, `ProjectSealArchiver`, `ProjectSealer`, and `SealController` log sealing lifecycle events (`seal_symlink_rejected`, `seal_tool_unix_metadata_preserved`, `sealed_archive_*`) via `OgsLogger` with redacted `system_path` and `local_path` keys.

## Testing Expectations

- Add unit tests for validation, path handling, and offline guards.
- Add scene tests for UI gating of network features.
