---
name: mcp-visual-qa
description: >-
  Use this skill when visually inspecting the running OGS Launcher, verifying UI layout changes, capturing screenshots, inspecting the live SceneTree, simulating input (clicks or key presses), or executing runtime GDScript via the MCP bridge to ensure the application is visually working right.
---

# MCP Visual QA & Runtime Inspection (OGS Launcher)

This skill defines the standard procedure for launching OGS Launcher in the background and interacting with its `McpInteractionServer` AutoLoad (`res://autoloads/mcp_interaction_server.gd`) over TCP port `9090` (or the port configured in `GODOT_MCP_PORT`) using `mcp_client.py` or the `godot-bridge` MCP server tools.

## When to Use
- After modifying `main.tscn`, any `.tscn` scene in `scenes/`, `Control` layouts, dialogs, icons, or UI controllers (`scripts/launcher/`, `scripts/projects/`, `scripts/tools/`, `scripts/onboarding/`).
- During `issue_resolver` or `pr_reviewer` verification to confirm the app is visually working right and meets all UI acceptance criteria.
- When debugging runtime node hierarchies, signal wiring, dialog popups, or layout rect allocation.

## Step-by-Step Procedure

### 1. Ensure No Stale Godot Instance Holds Port 9090
Before starting a visual QA session, stop any lingering Godot background instances so your new session runs the latest code and binds port `9090` cleanly:
```bash
# Linux (Bash)
pkill -f '[Gg]odot' || true
```
```powershell
# Windows (PowerShell)
Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue
```

### 2. Import Assets & Launch OGS Launcher in the Background
First run a fast headless import pass if any new resources or scripts were added:
```bash
# Linux (Bash)
godot --headless --editor --quit
# Or against an active worktree:
godot --headless --editor --quit --path .worktrees/issue-<number>
```
```powershell
# Windows (PowerShell)
godot --headless --editor --quit
# Or against an active worktree:
godot --headless --editor --quit --path .worktrees/issue-<number>
```

Next, launch the windowed application in the background using `run_command` with `IsDaemon: true` and `WaitMsBeforeAsync: 2000` (optionally setting `OGS_LIBRARY_ROOT` if you want an isolated test library directory):
- **Linux (Ubuntu 26.04 LTS / Bash):**
  - If an X11 (`DISPLAY`) or Wayland (`WAYLAND_DISPLAY`) desktop session is active, launch `godot` directly:
    ```bash
    # Active desktop session:
    godot --path .worktrees/issue-<number>
    # With isolated test library:
    OGS_LIBRARY_ROOT=/tmp/ogs_qa_lib godot --path .worktrees/issue-<number>
    ```
  - On headless Linux environments without an active display server, wrap the launch with `xvfb-run -a` so Godot renders frames to a virtual framebuffer (Godot's `--headless` disables rendering and prevents `screenshot` capture):
    ```bash
    xvfb-run -a godot --path .worktrees/issue-<number>
    ```
- **Windows (PowerShell):**
  ```powershell
  # Standard launch (or omit --path when running from repo root):
  godot --path .worktrees/issue-<number>
  # With isolated test library:
  $env:OGS_LIBRARY_ROOT = "C:\Temp\ogs_qa_lib"; godot --path .worktrees/issue-<number>
  ```

### 3. Verify Bridge Readiness (`ping`)
Check that `McpInteractionServer` is listening on `127.0.0.1:9090`:
```bash
# Linux (Bash)
python3 mcp_client.py ping
```
```powershell
# Windows (PowerShell)
python mcp_client.py ping
```
*(Note: `python` also works if Python 3 is mapped to `python` in `PATH`.)*
If the launcher is still booting, wait a moment and retry `ping` until it returns `{"status": "ok"}`.

### 4. Inspect UI, SceneTree, and Screenshots
Use `mcp_client.py` (or the `godot-bridge` MCP server tools such as `game_screenshot`, `game_get_ui`, `game_get_scene_tree`, `game_click`, `game_eval`) to inspect and interact with the running application:
```bash
# Capture a screenshot to screenshot.png (and res://agent_screenshot.png)
python mcp_client.py screenshot

# Dump the full SceneTree hierarchy as formatted JSON
python mcp_client.py get_scene_tree

# List all visible Control nodes with their global positions, sizes, and text
python mcp_client.py get_ui_elements

# Inspect properties, signals, methods, and children of a specific node
python mcp_client.py get_node_info /root/Main

# Read or modify a specific node property
python mcp_client.py get_property /root/Main/AppLayout/Content/PageProjects visible
python mcp_client.py set_property /root/Main/AppLayout/Content/PageProjects visible true

# Simulate user input (mouse click at x, y or keyboard key/action press)
python mcp_client.py click 120 180
python mcp_client.py key_press ENTER

# Advance a specific number of frames
python mcp_client.py wait 5

# Check FPS, frame times, and orphan node counts
python mcp_client.py get_performance

# Execute runtime GDScript snippets (also useful if unfocused window clicks do not trigger navigation)
python mcp_client.py eval "return get_viewport().get_visible_rect().size"
```
*(On Ubuntu 26.04 LTS, use `python3` if `python` is not symlinked in `PATH`.)*
- **Unfocused Window Click Fallback:** If `mcp_client.py click <x> <y>` does not trigger button navigation or dialog actions on an unfocused desktop or `xvfb-run` window, use `python mcp_client.py eval` to invoke the controller navigation method or emit the target button's `pressed` signal directly before capturing `screenshot.png`.
- After running `screenshot`, use the `read_file` tool on `screenshot.png` to visually inspect the rendered frame and confirm the application is visually working right (no text clipping, overlapping controls, broken icons, or misaligned dialogs).

### 5. Mandatory Cleanup (Release Port 9090 & File Locks)
**CRITICAL:** As soon as visual QA is complete, you **must** immediately terminate the background daemon task via `manage_task` (`kill`) AND ensure no stray Godot process remains on the host so it releases port `9090` and unlocks `.godot/` and `.import/` files (otherwise `git worktree remove` or branch switches on Windows can fail), and remove temporary screenshots:
```bash
# Linux (Bash)
pkill -f '[Gg]odot' || true
rm -f screenshot* agent_screenshot*
```
```powershell
# Windows (PowerShell)
Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue
Get-ChildItem -Path screenshot*, agent_screenshot* -ErrorAction SilentlyContinue | Remove-Item -Force
```
