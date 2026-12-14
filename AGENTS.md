# AI Agent Guidelines for OGS Launcher

Welcome to the **Open Game Stack (OGS) Launcher** repository. This file is the primary entry point for AI coding agents working in this workspace.

## 1. Project Mission & Core Architecture

**Vision:** "Sovereignty Over Subscription." OGS Launcher is a portable, pre-configured desktop application built in **Godot 4.7.2 (Stable)** that manages open-source game development tools into version-controlled **"Frozen Stacks."**

All code changes must strictly preserve these four architectural pillars:
1. **Air-Gap First:** Every feature must function in a strictly offline, air-gapped environment. No external network calls, analytics, or telemetry outside the explicit tool-download flows in `scripts/network/` and `scripts/mirror/`. All socket operations must respect `OfflineEnforcer` and `SocketBlocker`.
2. **Zero External Dependencies:** Avoid external installers, Windows registry dependencies, or unapproved system modifications. Central Library paths must be resolved through `PathResolver` (`scripts/library/path_resolver.gd`), which supports environment-variable isolation (`OGS_LIBRARY_ROOT`) for testing.
3. **MOSA Modularity:** Keep UI orchestration, domain logic, manifest parsing, and file operations cleanly separated across `scripts/` submodules. Avoid growing God classes in `main.gd` or page controllers.
4. **Defensive Security:** Treat `ogs_stack.json`, `ogs_config.json`, `repository.json`, and downloaded ZIP archives as untrusted input. Enforce SHA-256 verification and guard all file/archive paths against directory traversal (`../`) and zip-slip attacks. See `docs/SECURITY_CONSIDERATIONS.md`.

---

## 2. Environment & Shell Rules

- **Dual-OS Host Detection:** Detect and follow the active host operating system and shell reported by your runtime environment:
  - **Linux (Ubuntu 26.04 LTS) with Bash:** Use standard POSIX/Bash syntax (`&&` or `;`, `export VAR=...`, `rm -f`, `pkill`). Ensure shell scripts (`*.sh`) retain strict LF line endings.
  - **Windows 11 with PowerShell (5.1+):** Use proper PowerShell syntax (`;` instead of `&&` in Windows PowerShell 5.1, `$env:VAR = ...`, `Remove-Item`, `Stop-Process`). Never use POSIX utilities (`grep`, `ls`, `cat`, `sed`, `awk`) in PowerShell, and never pass PowerShell parameters (such as `-ErrorAction SilentlyContinue`) to external CLI commands like `git` or `gh`.
- **Native File & Search Tools (Both OSes):** Never generate `.gd`, `.tscn`, `.tres`, `.sh`, or `.md` files using shell redirection (`>`, `Out-File`, or `Set-Content` without UTF-8 encoding), as UTF-16 LE, UTF-8 BOMs, or CRLF mismatches can cause Godot parser errors (`Parse Error: Expected '['`) or script failures. Always use your native agent file/search tools (`read_file`, `write_file`, `edit_file`).
- **Writing Style (No Em-Dashes or En-Dashes):** Never use em-dashes (U+2014) or en-dashes (U+2013, when used as parenthetical dashes) in code comments, documentation, commit messages, issue bodies, or PR descriptions. Use commas, colons, parentheses, or separate sentences instead.
- **GitHub CLI (`gh`) Token Scope Guardrail:** Never run bare `gh issue view <id>` or `gh pr view <id>` commands, as they can fail with `read:project` token scope errors. Always pass explicit `--json` fields:
  - `gh issue view <id> --json number,title,body,state,labels,assignees`
  - `gh pr view <id> --json number,title,body,state,baseRefName,headRefName,commits,files`

---

## 3. Tech Stack, Logging & Testing Conventions

- **Engine Version:** Godot 4.7.2 (Stable). Strictly use Godot 4.x GDScript syntax (`instantiate()`, `@onready`, `@export`, `Callable` signal connections, `await`) and **static typing** for all variables, parameters, and return types across both `scripts/` and `tests/`.
- **Godot CLI Executable:**
  - Global command in `PATH` on both platforms: `godot` (for example, `Godot_v4.7.2-stable_linux.x86_64` symlinked/added to `PATH` on Ubuntu 26.04 LTS, or `Godot_v4.7.2-stable_win64_console.exe` wrapped in `PATH` on Windows 11).
  - Never run `--check-only` without `-s <script.gd>` (or `--script <script.gd>`).
- **Structured Logging (`OgsLogger`):**
  - Never use raw `print()` for operational events in production code.
  - Always preload and reference `scripts/logging/logger.gd` as `OgsLogger` (do **not** name the constant `Logger`, which collides with Godot 4's built-in `Logger` class):
    ```gdscript
    const OgsLogger = preload("res://scripts/logging/logger.gd")
    ```
  - Never log sensitive user paths, credentials, or tokens (`system_path`, `absolute_path`, and `local_path` keys are automatically redacted by `OgsLogger`).
- **Automated Test Suite (`tests/test_runner.gd`):**
  - All unit and scene test suites live in `tests/*_tests.gd`, extend `RefCounted`, declare a `class_name`, and implement `func run() -> Dictionary` returning `{"passed": int, "failed": int, "failures": Array}`.
  - **CRITICAL REGISTRATION STEP:** `tests/test_runner.gd` does **not** auto-discover test files on disk. Whenever you add a new script with a `class_name` or a new test suite file, you **MUST** register it in `tests/test_runner.gd` (add `load("res://scripts/...")` in the preload section and append `"res://tests/<your_suite>_tests.gd"` to `test_files`).
  - Scene tests must explicitly `.free()` all instantiated UI nodes before returning to prevent ObjectDB leaks.
  - Run the test suite headlessly on Linux (Bash) or Windows (PowerShell):
    ```bash
    # Linux (Bash)
    godot --headless --editor --quit
    godot --headless -s res://tests/test_runner.gd
    ```
    ```powershell
    # Windows (PowerShell)
    godot --headless --editor --quit
    godot --headless -s res://tests/test_runner.gd
    ```
- **Runtime Visual QA via MCP Bridge (`McpInteractionServer` & `mcp_client.py`):**
  - [`McpInteractionServer`](autoloads/mcp_interaction_server.gd) runs as an AutoLoad in debug builds on `127.0.0.1:9090` (configurable via `GODOT_MCP_PORT`), paired with the zero-dependency [`mcp_client.py`](mcp_client.py) CLI and the `godot-bridge` MCP server.
  - Whenever modifying scenes (`main.tscn`, `scenes/*.tscn`), UI layouts, dialogs, icons, or UI controllers, launch the application in the background (with `IsDaemon: true`, using `xvfb-run -a` on Linux if no desktop display server is active) and use MCP (`python mcp_client.py ping`, `screenshot`, `get_ui_elements`, `get_scene_tree`, `click`, `eval`, or `godot-bridge` MCP tools) to visually inspect `screenshot.png` with `read_file` and verify the application is visually working right (see [`.agents/skills/mcp-visual-qa/SKILL.md`](.agents/skills/mcp-visual-qa/SKILL.md)).
  - Immediately terminate the background Godot instance via `manage_task` (`kill`) plus `pkill -f '[Gg]odot' || true` (Linux Bash) or `Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue` (Windows PowerShell) after visual QA to release port `9090` and any file locks.
- **Godot `.uid` Files:** Always stage and commit generated `.uid` metadata files alongside any new or moved `.gd` scripts or resources.

---

## 4. Workflows, Skills & Canonical Documentation

This project uses a structured multi-agent workflow for issue creation, resolution, PR review, and release management:

### Agent Skills (`.agents/skills/`)
- **Issue Orchestration (`.agents/skills/issue-orchestration/SKILL.md`):** Defines how the primary orchestrator spawns and manages single-task `issue_creator`, `issue_resolver`, and `pr_reviewer` subagents sequentially with 10-minute liveness timers and strict user authorization gates.
- **MCP Visual QA (`.agents/skills/mcp-visual-qa/SKILL.md`):** Defines the step-by-step procedure for interactive runtime inspection, UI verification, and screenshot QA using `McpInteractionServer` and `mcp_client.py`.
- **Release Management (`.agents/skills/release-management/SKILL.md`):** Defines the `release_manager` subagent pipeline for dispatching, monitoring, verifying, and publishing Windows and Linux release packages via GitHub Actions, `scripts/release/build_release_package.ps1`, and `scripts/release/build_release_package.sh`.
- **Code Review (`.agents/skills/code-review/SKILL.md`):** Structured checklist for reviewing GDScript, `.tscn`, `.tres`, and `project.godot` diffs against Godot 4.7.2 and OGS standards.

### Canonical Workflow Guides (`docs/`)
- **Creating Issues:** [docs/CREATING_ISSUES.md](docs/CREATING_ISSUES.md)
- **Resolving Issues:** [docs/RESOLVING_ISSUES.md](docs/RESOLVING_ISSUES.md)
- **Reviewing & Merging PRs:** [docs/REVIEWING_AND_MERGING_PRS.md](docs/REVIEWING_AND_MERGING_PRS.md)
- **Automated Testing Guide:** [docs/TESTING.md](docs/TESTING.md)
- **Manual Testing Guide:** [docs/MANUAL_TESTING.md](docs/MANUAL_TESTING.md)
- **Project Architecture & Roadmap:** [docs/Design_Doc.md](docs/Design_Doc.md) and [docs/The_Plan.md](docs/The_Plan.md)
- **Release Packaging Guide:** [docs/RELEASE_PACKAGING.md](docs/RELEASE_PACKAGING.md)
