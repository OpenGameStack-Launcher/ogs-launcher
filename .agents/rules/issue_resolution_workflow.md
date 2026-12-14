---
name: Issue Resolution Workflow
description: The standard workflow for triaging, implementing, testing, and opening Pull Requests for GitHub issues in OGS Launcher.
trigger: always_on
---

# Issue Resolution Workflow

When tasked with resolving GitHub issues, follow the canonical specifications in [docs/RESOLVING_ISSUES.md](../../docs/RESOLVING_ISSUES.md). When asked to orchestrate multi-issue creation, resolution, and PR review using subagents, activate the `issue-orchestration` skill (`.agents/skills/issue-orchestration/SKILL.md`).

## 1. Triage & Select an Issue
- Fetch open issues using:
  ```bash
  # Linux (Bash)
  gh issue list --state open --limit 50 --json number,title,labels,body
  ```
  ```powershell
  # Windows (PowerShell)
  gh issue list --state open --limit 50 --json number,title,labels,body
  ```
- **CRITICAL:** Never run a bare `gh issue view <id>` command without `--json` (it can fail with `read:project` token scope errors). Always use:
  ```bash
  # Linux (Bash)
  gh issue view <number> --json number,title,body,state,labels,assignees
  ```
  ```powershell
  # Windows (PowerShell)
  gh issue view <number> --json number,title,body,state,labels,assignees
  ```
- Check for `Depends on #<number>` in the issue body. Only select an issue whose dependencies are `CLOSED` and merged into `main`.
- Work on issues **one at a time**, prioritizing critical/high severity and foundational modules (`scripts/config`, `scripts/manifest`, `scripts/library`, `scripts/network`) before localized UI changes, starting with the lowest issue number in the top priority tier unless specified otherwise.

## 2. Create an Isolated Worktree Branch
- Follow `git_workflow.md`: always work inside `.worktrees/`, never directly on `main`:
  ```bash
  # Linux (Bash)
  git fetch origin
  git worktree add .worktrees/issue-<number> -b fix/issue-<number>-<short-description> origin/main
  ```
  ```powershell
  # Windows (PowerShell)
  git fetch origin
  git worktree add .worktrees/issue-<number> -b fix/issue-<number>-<short-description> origin/main
  ```
  *(Use `feature/issue-<number>-<short-description>` for enhancements, or `docs/issue-<number>-<short-description>` for documentation issues).*

## 3. Implement the Fix
- Write clean, statically typed Godot 4.7.2 GDScript meeting every item in the issue's Acceptance Criteria.
- Preserve OGS architectural rules: air-gap first (`OfflineEnforcer`, `SocketBlocker`), portable paths (`PathResolver`), and path traversal protection.
- Add `##` docstrings to new functions and log operational events using `const OgsLogger = preload("res://scripts/logging/logger.gd")` (never alias as `Logger` and never log sensitive user paths).

## 4. Automated Testing & Agentic Visual QA (MCP Bridge)
- Add or update unit or scene tests in `tests/*_tests.gd` (`extends RefCounted`, `class_name`, `func run() -> Dictionary`). Ensure scene tests `.free()` all created UI nodes.
- **CRITICAL:** Register any new `class_name` script and any new `tests/*_tests.gd` suite inside `tests/test_runner.gd`.
- Run the headless import pass and test suite inside the worktree:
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
- All tests **MUST** pass (`tests failed: 0`, exit code `0`) before proceeding.
- **Agentic Visual QA (MCP Bridge):** When the issue touches UI layout, scenes (`main.tscn`, `scenes/*.tscn`), dialogs, icons, or visual elements, launch the worktree app in the background with `IsDaemon: true` (`godot --path .worktrees/issue-<number>`, or `xvfb-run -a godot --path .worktrees/issue-<number>` on headless Linux without an active display server) and use the MCP bridge (`python mcp_client.py ping`, `python mcp_client.py screenshot`, `python mcp_client.py get_ui_elements`, `python mcp_client.py get_scene_tree`, `python mcp_client.py eval`, or `godot-bridge` MCP tools; see `.agents/skills/mcp-visual-qa/SKILL.md`) to inspect `screenshot.png` with `read_file` and verify the app is visually working right. Immediately terminate the background Godot instance via `manage_task` (`kill`) plus `pkill -f '[Gg]odot' || true` (Linux Bash) or `Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue` (Windows PowerShell) after visual QA.

## 5. Commit & Open Pull Request
- Run `git status` inside the worktree and ensure all modified files and generated `.uid` files are staged and committed.
- Push the branch to origin (`git push -u origin HEAD`).
- Write the PR description to `pr_body.md` using `write_file` (following `.github/pull_request_template.md`, including `Resolves #<number>` and the **Handoff for PR Reviewer & Documentation Agent** section), create the PR, and remove `pr_body.md`:
  ```bash
  # Linux (Bash)
  gh pr create --title "<type>: <short description> (Resolves #<number>)" --body-file pr_body.md --base main
  rm -f pr_body.md
  ```
  ```powershell
  # Windows (PowerShell)
  gh pr create --title "<type>: <short description> (Resolves #<number>)" --body-file pr_body.md --base main
  Remove-Item -Path pr_body.md -Force -ErrorAction SilentlyContinue
  ```

## 6. Handoff Boundaries
- **Do not update project documentation** (`docs/The_Plan.md`, `docs/TESTING.md`, `docs/MANUAL_TESTING.md`, `README.md`) during the resolver step unless the issue itself is a documentation issue; provide handoff notes in the PR body for the PR Reviewer & Documentation Steward.
- **Do not merge the PR** from the resolver role. Either hand off to the `pr_reviewer` subagent (when running the authorized `issue-orchestration` pipeline) or report the PR URL to the user.
