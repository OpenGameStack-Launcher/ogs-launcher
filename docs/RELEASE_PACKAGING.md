# Release Packaging Guide (Windows & Linux)

This guide defines the repeatable process to produce downloadable OGS Launcher release packages for Windows x64 and Linux x86_64 and orchestrate dual-OS releases via GitHub Actions.

## Goal

Produce standalone, portable distribution packages for both target platforms:
- **Windows x64:** A standalone `.zip` package (`OGS-Launcher-win64-<version>.zip`) containing `OGS-Launcher.exe`, `OGS-Launcher.pck`, and `README.txt`, accompanied by a `.zip.sha256` checksum file.
- **Linux x86_64:** A standalone `.tar.gz` package (`OGS-Launcher-linux-x86_64-<version>.tar.gz`) containing `OGS-Launcher.x86_64` (with `0755` executable permissions preserved), `OGS-Launcher.pck`, and `README.txt`, accompanied by a `.tar.gz.sha256` checksum file.

## Versioning Standard

OGS Launcher follows semantic versioning (`X.Y.Z`, such as `0.3.0`):
- Release tags follow the pattern `v<version>` (e.g., `v0.3.0`).
- Standard releases are published as "Latest" on GitHub Releases (dropping previous alpha designations and prerelease flags).
- Version strings are strictly verified to ensure clean semver syntax (`^[0-9]+\.[0-9]+\.[0-9]+$`).

## Prerequisites

### Windows x64
- Windows 10/11 x64
- Godot 4.7.2 Stable executable installed at:
  - `C:\Program Files\Godot\Godot_v4.7.2-stable_win64\Godot_v4.7.2-stable_win64_console.exe` (or `Godot_v4.7.2-stable_win64.exe`)
- Godot 4.7.2 Windows export templates installed in `$env:APPDATA\Godot\export_templates\4.7.2.stable\`
- Passing launcher test suite (`tests/test_runner.gd`)
- `rcedit-x64.exe` available locally (default path: `C:\Tools\rcedit-x64.exe`)
- Multi-size Windows icon file at `Images/logo.ico`

### Linux x86_64
- Linux x86_64 (Ubuntu 22.04+ / 26.04 LTS or compatible distribution)
- Godot 4.7.2 Stable Linux x86_64 executable (`Godot_v4.7.2-stable_linux.x86_64`) available via `--godot-path`, `GODOT_PATH`, or `PATH` (`godot`)
- Godot 4.7.2 Linux export templates (`linux_debug.x86_64`, `linux_release.x86_64`) installed in `~/.local/share/godot/export_templates/4.7.2.stable/`
- Passing launcher test suite (`tests/test_runner.gd`)
- Standard GNU tools: `bash`, `tar`, and `sha256sum` (or `shasum`)
- Strict LF line endings preserved on `.sh` scripts (enforced via `*.sh text eol=lf` in `.gitattributes`)

### Windows Icon and Metadata Stamping

The Windows release packaging script performs deterministic post-export EXE patching with `rcedit`:
- Application icon (`Images/logo.ico`)
- Numeric 4-part Windows file and product version
- Version metadata strings (CompanyName, ProductName, FileDescription, InternalName, LegalCopyright, FileVersion, ProductVersion)

If `rcedit` or `Images/logo.ico` is missing, Windows packaging aborts immediately by design.

## Source Control Policy for `export_presets.cfg`

`export_presets.cfg` is tracked in git because it defines build-critical export configuration for both desktop presets:
- **Preset 0 (`Windows Desktop`):**
  - `platform="Windows Desktop"`
  - Default export path: `artifacts/release/OGS-Launcher-win64/OGS-Launcher.exe`
  - Icon wiring (`res://Images/logo.ico`) and binary formatting options
- **Preset 1 (`Linux`):**
  - `platform="Linux"`
  - `binary_format/architecture="x86_64"`, `binary_format/embed_pck=false`, `texture_format/s3tc_bptc=true`
  - Default export path: `artifacts/release/OGS-Launcher-linux-x86_64/OGS-Launcher.x86_64`
- Zero machine-specific paths, private keys, or credentials committed to source control

## Automated Workflows (GitHub Actions)

### 1. Continuous Integration (`.github/workflows/ci.yml`)

Triggers via `workflow_dispatch` for pre-merge PR verification and automatically on `push` to `main` across two parallel OS jobs:
- **Triggered manually** on feature branches by the `pr_reviewer` agent as the final pre-merge verification gate (`gh workflow run ci.yml --ref <headRefName>`).
- **Triggered automatically** on pushes and merges to `main` to ensure branch health.

1. **`test-and-package-smoke` (`windows-latest`):**
   - Caches Godot 4.7.2 Stable, Windows export templates, and `rcedit-x64.exe`.
   - Performs headless editor import (`godot --headless --editor --quit`).
   - Runs full test suite (`godot --headless -s res://tests/test_runner.gd`).
   - Runs packaging smoke check (`build_release_package.ps1 -Version 0.0.0-ci -SkipTests -SkipZip`).
   - Validates executable export and metadata stamping.
2. **`test-and-package-smoke-linux` (`ubuntu-latest`):**
   - Caches Godot 4.7.2 Stable Linux x86_64 and Linux export templates (`~/.local/share/godot/export_templates/4.7.2.stable/`).
   - Performs headless editor import (`godot --headless --editor --quit`).
   - Runs full test suite (`godot --headless -s res://tests/test_runner.gd`).
   - Runs packaging smoke check (`bash ./scripts/release/build_release_package.sh --version 0.0.0-ci --skip-tests`).
   - Verifies executable permissions (`0755`) on `OGS-Launcher.x86_64`, `tar -tzvf` archive listing, and `sha256sum -c` verification.

### 2. Automated Dual-OS Release Publishing (`.github/workflows/release.yml`)

Triggered via `workflow_dispatch` on `main`:
1. **`build-win64` (`windows-latest`):**
   - Validates semantic version input (`^[0-9]+\.[0-9]+\.[0-9]+$`) and ensures tag `v<version>` does not exist.
   - Runs the full test suite and builds the Windows package (`scripts/release/build_release_package.ps1 -Version <version>`).
   - Verifies `OGS-Launcher.exe` metadata, ZIP integrity, and SHA-256 hash, then uploads `release-artifacts-win64`.
2. **`build-linux64` (`ubuntu-latest`):**
   - Validates semantic version input and ensures tag `v<version>` does not exist.
   - Runs the full test suite and builds the Linux package (`bash ./scripts/release/build_release_package.sh --version <version>`).
   - Verifies `0755` binary permissions, `.tar.gz` listing, and `sha256sum -c` match, then uploads `release-artifacts-linux64`.
3. **`publish-release` (`needs: [build-win64, build-linux64]`):**
   - Downloads both `release-artifacts-win64` and `release-artifacts-linux64` into `artifacts/release/`.
   - Verifies all four release assets exist (`OGS-Launcher-win64-<version>.zip`, `OGS-Launcher-win64-<version>.zip.sha256`, `OGS-Launcher-linux-x86_64-<version>.tar.gz`, `OGS-Launcher-linux-x86_64-<version>.tar.gz.sha256`).
   - Creates and pushes git tag `v<version>`.
   - Publishes the Latest GitHub Release attaching all four assets and including both Windows and Linux SHA-256 checksums in the release notes.

## Manual Local Build Commands

### Windows x64 (PowerShell)

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\release\build_release_package.ps1 -Version 0.3.0
```

Optional flags:
- Skip tests during local development:
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\release\build_release_package.ps1 -Version 0.3.0 -SkipTests
```
- Skip zip packaging (staging only):
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\release\build_release_package.ps1 -Version 0.3.0 -SkipZip
```
- Explicit tool paths:
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\release\build_release_package.ps1 -Version 0.3.0 -GodotPath "C:\Custom\godot.exe" -RcEditPath "C:\Custom\rcedit-x64.exe"
```

### Linux x86_64 (Bash)

```bash
bash ./scripts/release/build_release_package.sh --version 0.3.0
```

Optional flags:
- Skip tests during local development:
```bash
bash ./scripts/release/build_release_package.sh --version 0.3.0 --skip-tests
```
- Skip `.tar.gz` archive packaging (staging only):
```bash
bash ./scripts/release/build_release_package.sh --version 0.3.0 --skip-archive
```
- Explicit Godot binary path:
```bash
bash ./scripts/release/build_release_package.sh --version 0.3.0 --godot-path /opt/godot/Godot_v4.7.2-stable_linux.x86_64
```
- Show CLI help:
```bash
bash ./scripts/release/build_release_package.sh --help
```

## Package Outputs

Artifacts are output under `artifacts/release/`:

### Windows x64 Outputs
- Staging folder: `artifacts/release/OGS-Launcher-win64-<version>/`
- ZIP package: `artifacts/release/OGS-Launcher-win64-<version>.zip`
- Checksum file: `artifacts/release/OGS-Launcher-win64-<version>.zip.sha256`
- Files included: `OGS-Launcher.exe` (stamped with icon and version info), `OGS-Launcher.pck`, `README.txt`

### Linux x86_64 Outputs
- Staging folder: `artifacts/release/OGS-Launcher-linux-x86_64-<version>/`
- Tarball package: `artifacts/release/OGS-Launcher-linux-x86_64-<version>.tar.gz`
- Checksum file: `artifacts/release/OGS-Launcher-linux-x86_64-<version>.tar.gz.sha256`
- Files included: `OGS-Launcher.x86_64` (`0755` executable), `OGS-Launcher.pck`, `README.txt`

## Metadata & Integrity Verification

### Windows Metadata Verification (PowerShell)

```powershell
$exe = "artifacts\release\OGS-Launcher-win64-<version>\OGS-Launcher.exe"
$v = (Get-Item $exe).VersionInfo
[PSCustomObject]@{
  FileVersion     = $v.FileVersion
  ProductVersion  = $v.ProductVersion
  CompanyName     = $v.CompanyName
  ProductName     = $v.ProductName
  FileDescription = $v.FileDescription
} | Format-List
```

### Windows Checksum Verification (PowerShell)

```powershell
$zip = "artifacts\release\OGS-Launcher-win64-<version>.zip"
(Get-FileHash -Path $zip -Algorithm SHA256).Hash.ToLower()
Get-Content "artifacts\release\OGS-Launcher-win64-<version>.zip.sha256"
```

### Linux Archive & Checksum Verification (Bash)

```bash
# Inspect archive layout and confirm 0755 executable permissions on OGS-Launcher.x86_64
tar -tzvf "artifacts/release/OGS-Launcher-linux-x86_64-<version>.tar.gz"

# Verify SHA-256 checksum
(cd artifacts/release && sha256sum -c "OGS-Launcher-linux-x86_64-<version>.tar.gz.sha256")
```

## Release History

| Version | Tag | Date | Distribution |
|---------|-----|------|--------------|
| 0.1.0-alpha | v0.1.0-alpha | 2026-03-13 | Pre-release |
| 0.1.1-alpha | v0.1.1-alpha | 2026-03-20 | Pre-release |
| 0.1.2-alpha | v0.1.2-alpha | 2026-03-27 | Pre-release |
| 0.1.3-alpha | v0.1.3-alpha | 2026-04-03 | Pre-release |
| 0.1.4-alpha | v0.1.4-alpha | 2026-04-10 | Pre-release |
| 0.1.5-alpha | v0.1.5-alpha | 2026-04-17 | Pre-release |
| 0.2.0 | v0.2.0 | 2026-11-01 | Full Release |
| 0.3.0 | v0.3.0 | 2026-12-14 | Latest (Full Release) |
