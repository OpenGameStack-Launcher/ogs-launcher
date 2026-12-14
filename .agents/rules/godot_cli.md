---
name: Godot CLI Usage
description: Guidelines for running Godot 4.7.2 CLI commands (imports, syntax checks, and headless tests) safely on Linux (Ubuntu 26.04 LTS) and Windows 11.
trigger: always_on
---

# Godot CLI Usage Rules

When executing the Godot 4.7.2 engine from the terminal using `godot` in `PATH` (for example, `Godot_v4.7.2-stable_linux.x86_64` on Ubuntu 26.04 LTS or `Godot_v4.7.2-stable_win64_console.exe` wrapped in `PATH` on Windows 11), strictly adhere to the following rules to prevent the application from hanging in the background:

1. **Syntax Checking**:
   - **NEVER** run `--check-only` without specifying a script. Doing so will boot the entire Godot main scene invisibly and hang the task runner indefinitely.
   - **ALWAYS** append `--script <path_to_script.gd>` or `-s <path_to_script.gd>` when using `--check-only`.

2. **Headless Class & Asset Registration**:
   - When adding a new `.gd` script with a `class_name`, a new `.tscn` scene, or new assets, run a one-shot headless editor import pass first so Godot registers the resources and `.uid` files:
     ```bash
     # Linux (Bash)
     godot --headless --editor --quit
     ```
     ```powershell
     # Windows (PowerShell)
     godot --headless --editor --quit
     ```

3. **Running the Automated Test Suite**:
   - Run the headless test runner from the repository or worktree root:
     ```bash
     # Linux (Bash)
     godot --headless -s res://tests/test_runner.gd
     ```
     ```powershell
     # Windows (PowerShell)
     godot --headless -s res://tests/test_runner.gd
     ```
   - Remember that `tests/test_runner.gd` does **not** auto-discover test files on disk. Any new `class_name` script must be preloaded in `tests/test_runner.gd`, and any new `tests/*_tests.gd` file must be added to the `test_files` array in `tests/test_runner.gd`.

4. **Runtime Visual QA via MCP Bridge (`McpInteractionServer` & `mcp_client.py`)**:
   - When verifying UI layout, scenes, dialogs, icons, or visual behavior (see `.agents/skills/mcp-visual-qa/SKILL.md`), stop any stale Godot processes first:
     - **Linux (Bash):** `pkill -f '[Gg]odot' || true`
     - **Windows (PowerShell):** `Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue`
   - Then launch OGS Launcher in the background with `IsDaemon: true` (`godot --path .worktrees/issue-<number>`, or `xvfb-run -a godot --path .worktrees/issue-<number>` on headless Linux without an active display server).
   - Query and inspect the live application over `127.0.0.1:9090` using `python mcp_client.py ping`, `python mcp_client.py screenshot`, `python mcp_client.py get_ui_elements`, `python mcp_client.py get_scene_tree`, `python mcp_client.py click <x> <y>`, `python mcp_client.py eval` (or the `godot-bridge` MCP server tools), and view `screenshot.png` with `read_file` to ensure the app is visually working right.

5. **Lingering Process Cleanup**:
   - Remember that running Godot with `--headless` does not automatically exit unless `--quit` is passed or the script calls `quit()`.
   - Whenever a background Godot instance is started for visual QA or by mistake, immediately terminate it via `manage_task` (`kill`) plus `pkill -f '[Gg]odot' || true` (Linux Bash) or `Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue` (Windows PowerShell) so it releases port `9090` and does not lock worktree files.
