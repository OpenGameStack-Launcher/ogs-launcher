#!/usr/bin/env bash
set -euo pipefail

VERSION="0.2.0"
GODOT_ARG=""
SKIP_TESTS=0
SKIP_ARCHIVE=0

write_step() {
    printf '[OGS Release Build] %s\n' "$1"
}

usage() {
    cat <<'EOF'
Usage: build_release_package.sh [options]

Options:
  --version <version>      Release version string (default: 0.2.0)
  --godot-path <path>      Explicit path to Godot 4.7.2 Linux executable
  --skip-tests             Skip running the headless test suite before export
  --skip-archive           Stage release files without creating .tar.gz or .sha256
  -h, --help               Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "Error: --version requires a non-empty value." >&2
                exit 1
            fi
            VERSION="$2"
            shift 2
            ;;
        --version=*)
            VERSION="${1#--version=}"
            if [[ -z "$VERSION" ]]; then
                echo "Error: --version requires a non-empty value." >&2
                exit 1
            fi
            shift
            ;;
        --godot-path)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "Error: --godot-path requires a non-empty path." >&2
                exit 1
            fi
            GODOT_ARG="$2"
            shift 2
            ;;
        --godot-path=*)
            GODOT_ARG="${1#--godot-path=}"
            if [[ -z "$GODOT_ARG" ]]; then
                echo "Error: --godot-path requires a non-empty path." >&2
                exit 1
            fi
            shift
            ;;
        --skip-tests)
            SKIP_TESTS=1
            shift
            ;;
        --skip-archive)
            SKIP_ARCHIVE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: Unknown argument '$1'." >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [[ -z "$VERSION" || "$VERSION" == *"/"* || "$VERSION" == *"\\"* || "$VERSION" == *".."* ]]; then
    echo "Error: Invalid version string '$VERSION'." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
EXPORT_PRESET_PATH="$REPO_ROOT/export_presets.cfg"
ARTIFACT_ROOT="$REPO_ROOT/artifacts/release"
STAGING_DIR_NAME="OGS-Launcher-linux-x86_64-$VERSION"
STAGING_DIR="$ARTIFACT_ROOT/$STAGING_DIR_NAME"
ARCHIVE_NAME="$STAGING_DIR_NAME.tar.gz"
ARCHIVE_PATH="$ARTIFACT_ROOT/$ARCHIVE_NAME"
SHA_PATH="$ARTIFACT_ROOT/$ARCHIVE_NAME.sha256"

write_step "Repository root: $REPO_ROOT"

RESOLVED_GODOT=""
if [[ -n "$GODOT_ARG" ]]; then
    RESOLVED_GODOT="$GODOT_ARG"
elif [[ -n "${GODOT_PATH:-}" ]]; then
    RESOLVED_GODOT="$GODOT_PATH"
else
    if command -v godot >/dev/null 2>&1; then
        RESOLVED_GODOT="$(command -v godot)"
    elif command -v Godot_v4.7.2-stable_linux.x86_64 >/dev/null 2>&1; then
        RESOLVED_GODOT="$(command -v Godot_v4.7.2-stable_linux.x86_64)"
    else
        for candidate in \
            "$HOME/tools/godot/Godot_v4.7.2-stable_linux.x86_64" \
            "$HOME/tools/godot/godot" \
            "/usr/local/bin/godot" \
            "/usr/bin/godot"; do
            if [[ -x "$candidate" ]]; then
                RESOLVED_GODOT="$candidate"
                break
            fi
        done
    fi
fi

if [[ -z "$RESOLVED_GODOT" || ! -x "$RESOLVED_GODOT" ]]; then
    echo "Error: Godot executable not found or not executable: '$RESOLVED_GODOT'. Specify --godot-path or set GODOT_PATH." >&2
    exit 1
fi

write_step "Using Godot executable: $RESOLVED_GODOT"

if [[ ! -f "$EXPORT_PRESET_PATH" ]]; then
    echo "Error: Missing export_presets.cfg at repo root ($EXPORT_PRESET_PATH)." >&2
    exit 1
fi

mkdir -p "$ARTIFACT_ROOT"
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"

if [[ "$SKIP_TESTS" -eq 0 ]]; then
    write_step "Running test suite before packaging"
    START_TS="$(date +%s)"
    if ! "$RESOLVED_GODOT" --headless --path "$REPO_ROOT" --script res://tests/test_runner.gd; then
        echo "Error: Test suite failed. Packaging aborted." >&2
        exit 1
    fi
    END_TS="$(date +%s)"
    ELAPSED="$((END_TS - START_TS))"
    write_step "Tests passed in ${ELAPSED} seconds"
else
    write_step "Skipping tests (requested)"
fi

write_step "Exporting Linux x86_64 launcher executable"
EXPORT_PATH="$STAGING_DIR/OGS-Launcher.x86_64"
PCK_PATH="$STAGING_DIR/OGS-Launcher.pck"

if ! "$RESOLVED_GODOT" --headless --path "$REPO_ROOT" --export-release "Linux" "$EXPORT_PATH"; then
    echo "Error: Godot Linux export failed." >&2
    exit 1
fi

if [[ ! -f "$EXPORT_PATH" ]]; then
    echo "Error: Export did not produce OGS-Launcher.x86_64 in staging directory." >&2
    exit 1
fi

if [[ ! -f "$PCK_PATH" ]]; then
    echo "Error: Export did not produce OGS-Launcher.pck in staging directory." >&2
    exit 1
fi

chmod 0755 "$EXPORT_PATH"
write_step "Set executable permissions (0755) on OGS-Launcher.x86_64"

BUILD_UTC="$(date -u "+%Y-%m-%d %H:%M:%S")"
README_PATH="$STAGING_DIR/README.txt"
cat > "$README_PATH" <<EOF
OGS Launcher
============

Version: $VERSION
Build Date (UTC): $BUILD_UTC

Quick Start:
1. Keep OGS-Launcher.x86_64 and OGS-Launcher.pck in the same folder.
2. Run ./OGS-Launcher.x86_64 from your terminal or file manager.
3. Add or create a project with ogs_stack.json and ogs_config.json.

Notes:
- Tools are managed through the launcher using OGS manifests.
- For documentation and updates, visit https://github.com/OpenGameStack-Launcher/ogs-launcher
EOF

if [[ "$SKIP_ARCHIVE" -eq 0 ]]; then
    write_step "Creating distributable tar.gz archive"
    rm -f "$ARCHIVE_PATH" "$SHA_PATH"

    tar -czf "$ARCHIVE_PATH" -C "$ARTIFACT_ROOT" "$STAGING_DIR_NAME"

    if [[ ! -f "$ARCHIVE_PATH" ]]; then
        echo "Error: Archive creation failed: $ARCHIVE_PATH" >&2
        exit 1
    fi

    write_step "Calculating SHA-256 checksum"
    if command -v sha256sum >/dev/null 2>&1; then
        HASH="$(sha256sum "$ARCHIVE_PATH" | awk '{print tolower($1)}')"
    elif command -v shasum >/dev/null 2>&1; then
        HASH="$(shasum -a 256 "$ARCHIVE_PATH" | awk '{print tolower($1)}')"
    else
        echo "Error: Neither sha256sum nor shasum is available to compute SHA-256 checksum." >&2
        exit 1
    fi

    printf '%s  %s\n' "$HASH" "$ARCHIVE_NAME" > "$SHA_PATH"

    write_step "Release package ready: $ARCHIVE_PATH"
    write_step "SHA-256 Checksum: $HASH ($SHA_PATH)"
else
    write_step "Skipping tar.gz archive creation (requested)"
fi

write_step "Build complete"
printf 'Staging directory: %s\n' "$STAGING_DIR"
if [[ -f "$ARCHIVE_PATH" ]]; then
    printf 'Archive artifact: %s\n' "$ARCHIVE_PATH"
fi
if [[ -f "$SHA_PATH" ]]; then
    printf 'Checksum artifact: %s\n' "$SHA_PATH"
fi
