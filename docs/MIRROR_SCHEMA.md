# Mirror Repository Schema

## Overview

A mirror is a portable bundle of tool archives. The launcher reads a `repository.json` file to discover which tools and versions are available.

This schema supports both air-gapped local mirrors (archive paths) and remote repositories (archive URLs).

## File Location

```
mirror_root/
├── repository.json
└── tools/
    ├── godot/4.7.2/godot_4.7.2_win64.zip
    ├── blender/4.2/blender_4.2_win64.zip
    ├── krita/5.2/krita_5.2_win64.zip
    └── audacity/3.7/audacity_3.7_win64.zip
```

## Default Mirror Root

- Windows: `%LOCALAPPDATA%/OGS/Mirror`
- Linux/macOS: `~/.config/ogs-launcher/mirror`

## Schema Definition

### Root Fields

| Field | Type | Required | Description |
|------|------|----------|-------------|
| `schema_version` | Integer | Yes | Must be `1`. Future versions may extend this schema. |
| `mirror_name` | String | Yes | Human-readable mirror name (e.g., "OGS Standard Profile"). |
| `tools` | Array | Yes | Array of tool entries. Must contain at least one entry. |

### Tool Entry Fields

| Field | Type | Required | Description |
|------|------|----------|-------------|
| `id` | String | Yes | Tool identifier (e.g., `"godot"`, `"blender"`, `"git"`, `"vscodium"`). |
| `version` | String | Yes | Tool version (e.g., `"4.7.2"`, `"2.56.0.4"`, `"1.143.17232"`). |
| `platform` | String | No | Target host platform identifier (e.g., `"win64"`, `"linux-x86_64"`, `"macos"`). Optional for backward compatibility with schema v1 single-OS mirrors (omitted entries match `"win64"` and act as a fallback when no explicit platform entry exists). |
| `category` | String | No | Tool category for UI organization (e.g., `"Engine"`, `"2D"`, `"3D"`, `"Audio"`, `"Code"`). Launcher provides fallback mapping if omitted. |
| `executable_path` | String | Yes | Relative path to the executable file inside the extracted tool archive (e.g., `"Godot_v4.7.2-stable_win64.exe"`, `"blender.exe"`, `"cmd/git.exe"`, `"VSCodium.exe"`). |
| `archive_path` | String | Conditional | Relative path to the tool archive inside a local mirror. Required if `archive_url` is not provided. |
| `archive_url` | String | Conditional | Full URL to a remote archive. Required if `archive_path` is not provided. |
| `info_url` | String | No | Optional website URL describing the tool or version, such as a release page. |
| `sha256` | String | Yes | SHA-256 checksum (64 lowercase hex). Required for all tool archives. |
| `size` | Integer | No | Archive size in bytes (legacy field). |
| `size_bytes` | Integer | No | Archive size in bytes (preferred). |

## Example

```json
{
  "schema_version": 1,
  "mirror_name": "OGS Standard Profile",
  "tools": [
    {
      "id": "godot",
      "version": "4.7.2",
      "category": "Engine",
      "executable_path": "Godot_v4.7.2-stable_win64.exe",
      "archive_path": "tools/godot/4.7.2/godot_4.7.2_win64.zip",
      "info_url": "https://godotengine.org/releases/4.7.2/",
      "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
      "size_bytes": 123456789
    },
    {
      "id": "git",
      "version": "2.56.0.4",
      "category": "Code",
      "executable_path": "git-bash.exe",
      "archive_path": "tools/git/2.56.0.4/PortableGit-2.56.0.4-64-bit.7z.exe",
      "info_url": "https://git-scm.com/",
      "sha256": "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789",
      "size_bytes": 45678901
    }
  ]
}
```

### Remote Repository Example (Dual-OS)

```json
{
  "schema_version": 1,
  "mirror_name": "OGS Tool Catalog",
  "tools": [
    {
      "id": "godot",
      "version": "4.7.2",
      "platform": "win64",
      "category": "Engine",
      "executable_path": "Godot_v4.7.2-stable_win64.exe",
      "archive_url": "https://github.com/OpenGameStack-Launcher/ogs-frozen-stacks/releases/download/v2.0/godot-4.7.2-win64.zip",
      "info_url": "https://godotengine.org/releases/4.7.2/",
      "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
      "size_bytes": 123456789
    },
    {
      "id": "godot",
      "version": "4.7.2",
      "platform": "linux-x86_64",
      "category": "Engine",
      "executable_path": "Godot_v4.7.2-stable_linux.x86_64",
      "archive_url": "https://github.com/OpenGameStack-Launcher/ogs-frozen-stacks/releases/download/v2.0/godot-4.7.2-linux.tar.gz",
      "info_url": "https://godotengine.org/releases/4.7.2/",
      "sha256": "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210",
      "size_bytes": 119876543
    },
    {
      "id": "vscodium",
      "version": "1.143.17232",
      "platform": "win64",
      "category": "Code",
      "executable_path": "VSCodium.exe",
      "archive_url": "https://github.com/OpenGameStack-Launcher/ogs-frozen-stacks/releases/download/v3.0/VSCodium-win32-x64-1.143.17232.zip",
      "info_url": "https://vscodium.com/",
      "sha256": "879a8ddd85a9be2cfa96ba04f02c5e6659594412234ef0dc47e372848d4e66e9",
      "size_bytes": 98765432
    }
  ]
}
```

## Validation Rules

1. `schema_version` must be integer `1`.
2. `mirror_name` must be a non-empty string.
3. `tools` must be a non-empty array of objects.
4. Each tool entry must include `id`, `version`, `executable_path`, and one of `archive_path` or `archive_url`.
5. `platform` is optional. If provided, it must be a non-empty string (`tool_platform_invalid:<index>` is emitted otherwise).
6. `category` is optional. If provided, it must be a non-empty string.
7. `executable_path` is required and must be a non-empty string indicating the relative executable path.
8. `info_url` is optional. If provided, it must be a non-empty string.
9. `archive_path` must be a relative path inside the mirror root (no absolute paths or `..`).
10. `sha256` is required and must be 64 lowercase hex characters.
11. If `size` or `size_bytes` is provided, it must be an integer greater than `0`.

## Platform Filtering & Supported Archive Formats

- **Host OS Mapping (`MirrorRepository.get_current_platform_id()`):**
  - `"Windows"` maps to `"win64"`
  - `"Linux"` maps to `"linux-x86_64"`
  - `"macOS"` maps to `"macos"`
  - Unrecognized OS names map safely to lowercase (or `"unknown"` if empty).
- **Catalog Filtering & Precedence:**
  - `MirrorRepository.get_tools_for_platform()` filters the tool catalog to entries matching the active host platform so dual-OS catalogs do not display duplicate cards.
  - `MirrorRepository.get_tool_entry(tool_id, version, target_platform)` prefers an explicit `"platform"` match over any legacy entry omitting `"platform"`.
  - Legacy entries omitting `"platform"` continue to match `"win64"` (unless superseded by an explicit `"win64"` entry with the same `id` and `version`) and act as a fallback when no explicit entry exists.
- **Supported Archive Formats:**
  - Both local (`MirrorHydrator`) and remote (`RemoteMirrorHydrator`) hydration preserve archive suffixes when staging temporary downloads (via `BaseHydrator.extract_archive_suffix()`), stripping URL query strings and fragments.
  - Supported suffixes: `.zip`, `.tar.gz`, `.tgz`, `.tar.xz`, and `.AppImage` (unknown suffixes default safely to `.zip`).

## Tool Categories

The launcher organizes tools by category for UI presentation. Supported categories:

- **Engine**: Game engines and runtime environments (e.g., Godot)
- **2D**: 2D art, texture, and UI tools (e.g., Krita, GIMP)
- **3D**: 3D modeling and animation tools (e.g., Blender)
- **Audio**: Audio editing and processing tools (e.g., Audacity)
- **Code**: Code editors, version control systems, and programming tools (e.g., Git, VSCodium)

If the `category` field is omitted, the launcher provides fallback mappings:

| Tool ID | Default Category |
|---------|------------------|
| `godot` | Engine |
| `blender` | 3D |
| `krita` | 2D |
| `gimp` | 2D |
| `audacity` | Audio |
| `git` | Code |
| `vscodium` | Code |

New tools without a category field will display as "Unknown" in the UI.

## Operational Behavior

- The launcher reads `repository.json` from a local mirror root or remote repository URL.
- Tool archives are verified by `sha256` when present.
- Archives are extracted into the central library at `%LOCALAPPDATA%/OGS/Library/` (Windows) or `~/.config/ogs-launcher/library` (Linux/macOS).
- Remote repositories require network access and are blocked in offline mode.

---

Last updated: December 14, 2026
