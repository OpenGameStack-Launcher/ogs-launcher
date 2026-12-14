---
name: Pull Request Review and Merge Workflow
description: The standard workflow for reviewing Pull Requests, synchronizing documentation, running headless tests, merging, and cleaning up worktrees.
trigger: always_on
---

# Pull Request Review and Merge Workflow

When reviewing and merging Pull Requests, adhere to the canonical standards in [docs/REVIEWING_AND_MERGING_PRS.md](../../docs/REVIEWING_AND_MERGING_PRS.md) and `.agents/skills/code-review/SKILL.md`.

## 1. Discovery and Inspection
- Fetch open PRs using `gh pr list --state open`.
- **CRITICAL:** Never run a bare `gh pr view <ID>` command without `--json` (to avoid `read:project` token scope errors). Always inspect PR metadata and diffs using:
  ```bash
  # Linux (Bash)
  gh pr view <PR_ID> --json number,title,body,state,baseRefName,headRefName,commits,files
  gh pr diff <PR_ID>
  ```
  ```powershell
  # Windows (PowerShell)
  gh pr view <PR_ID> --json number,title,body,state,baseRefName,headRefName,commits,files
  gh pr diff <PR_ID>
  ```
- Audit the changes against:
  - **Acceptance Criteria & Dependencies:** All issue checklist items met; any `Depends on #X` issues closed and merged.
  - **Godot 4.7.2 & OGS Standards:** Static typing across `scripts/` and `tests/`, `##` docstrings, `const OgsLogger = preload("res://scripts/logging/logger.gd")` usage, air-gap safety (`OfflineEnforcer`, `SocketBlocker`), and path traversal protection.
  - **Test Coverage & Registration:** Adequate tests in `tests/*_tests.gd`, `.free()` called on UI nodes in scene tests, threads joined on exit, and any new test suites or `class_name` scripts registered in `tests/test_runner.gd`.

## 2. Worktree Reuse or Creation
- First check if the resolver's worktree already exists locally (e.g., `.worktrees/issue-<issue_number>` or `.worktrees/<headRefName>`).
  - **If it exists locally:** Perform your review, test execution, and documentation commits directly inside that existing worktree so you do not orphan it.
  - **If it does not exist locally:** Fetch the branch and create `.worktrees/review-pr-<PR_ID>`:
    ```bash
    # Linux (Bash)
    git fetch origin
    git worktree add .worktrees/review-pr-<PR_ID> <headRefName>
    ```
    ```powershell
    # Windows (PowerShell)
    git fetch origin
    git worktree add .worktrees/review-pr-<PR_ID> <headRefName>
    ```

## 3. Independent Test Execution & Visual QA (MCP Bridge)
- Inside the worktree, run the headless import pass and test suite:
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
- Confirm 0 failures (`tests failed: 0`, exit code `0`).
- **Visual QA (MCP Bridge):** If the PR modifies UI scenes, layouts, dialogs, icons, or visual behavior, launch the worktree app in the background with `IsDaemon: true` (`godot --path <worktree_path>`, or `xvfb-run -a godot --path <worktree_path>` on headless Linux without an active display server), run `python mcp_client.py ping`, `python mcp_client.py screenshot`, and `python mcp_client.py get_ui_elements` (or `python mcp_client.py eval` / `godot-bridge` MCP tools; see `.agents/skills/mcp-visual-qa/SKILL.md`), inspect `screenshot.png` with `read_file` to ensure the application is visually working right, and immediately stop the background Godot process via `manage_task` (`kill`) plus `pkill -f '[Gg]odot' || true` (Linux Bash) or `Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue` (Windows PowerShell).

## 4. Documentation Coordination & Fixes (Prior to Merge)
- As the **Documentation Steward**, review the PR's "Handoff for PR Reviewer & Documentation Agent" section and synchronize `docs/TESTING.md`, `docs/MANUAL_TESTING.md`, `docs/The_Plan.md`, `docs/*_SCHEMA.md`, and `README.md` as needed.
- If the PR needs documentation updates or minor review fixes (missing docstrings, comments, or logging), apply them inside the worktree, re-run tests, verify `git status` is clean, commit, and push to the PR branch:
  ```bash
  # Linux (Bash)
  git add -A
  git commit -m "docs: synchronize documentation and review updates for PR #<PR_ID>"
  git push origin HEAD:<headRefName>
  ```
  ```powershell
  # Windows (PowerShell)
  git add -A
  git commit -m "docs: synchronize documentation and review updates for PR #<PR_ID>"
  git push origin HEAD:<headRefName>
  ```

## 5. Safe Merge and Complete Cleanup
Once tests pass and documentation is pushed:
1. Dispatch and monitor the manual Dual-OS CI pre-merge gate (`ci.yml`) against the feature branch. Note that `gh workflow run ci.yml --ref <headRefName>` prints the workflow run URL directly (from which `<run_id>` can be extracted), or wait ~8 seconds before querying `gh run list`. Reviewers must confirm **BOTH** the Windows x64 (`test-and-package-smoke`) and Linux x64 (`test-and-package-smoke-linux`) jobs exit with code `0`:
   ```bash
   # Linux (Bash)
   gh workflow run ci.yml --ref <headRefName>
   sleep 8
   RUN_ID=$(gh run list --workflow=ci.yml --branch <headRefName> --event workflow_dispatch --limit 1 --json databaseId --jq ".[0].databaseId")
   gh run watch "$RUN_ID" --exit-status
   gh run view "$RUN_ID" --json jobs --jq '.jobs[] | {name, conclusion}'
   ```
   ```powershell
   # Windows (PowerShell)
   gh workflow run ci.yml --ref <headRefName>
   Start-Sleep -Seconds 8
   $runId = gh run list --workflow=ci.yml --branch <headRefName> --event workflow_dispatch --limit 1 --json databaseId --jq ".[0].databaseId"
   gh run watch $runId --exit-status
   gh run view $runId --json jobs --jq '.jobs[] | {name, conclusion}'
   ```
   Confirm the run exits with status code 0 and both OS jobs succeed before proceeding. (Note: on the bootstrap PR introducing this trigger, dispatch requires workflow_dispatch to exist on main).
2. Release any file locks held by Godot processes, return to `<repo_root>`, and remove any local worktrees for this issue/PR without passing PowerShell flags (such as `-ErrorAction SilentlyContinue`) to external `git` CLI commands:
   ```bash
   # Linux (Bash)
   pkill -f '[Gg]odot' || true
   cd "$(git rev-parse --show-toplevel)"
   git worktree remove .worktrees/issue-<issue_number> --force || true
   git worktree remove .worktrees/review-pr-<PR_ID> --force || true
   rm -rf .worktrees/issue-<issue_number> .worktrees/review-pr-<PR_ID>
   git worktree prune
   ```
   ```powershell
   # Windows (PowerShell)
   Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue
   Set-Location (git rev-parse --show-toplevel)
   git worktree remove .worktrees/issue-<issue_number> --force 2>$null
   git worktree remove .worktrees/review-pr-<PR_ID> --force 2>$null
   if (Test-Path ".worktrees/issue-<issue_number>") { Remove-Item -Path ".worktrees/issue-<issue_number>" -Recurse -Force -ErrorAction SilentlyContinue }
   if (Test-Path ".worktrees/review-pr-<PR_ID>") { Remove-Item -Path ".worktrees/review-pr-<PR_ID>" -Recurse -Force -ErrorAction SilentlyContinue }
   if (Test-Path ".git/worktrees/issue-<issue_number>") { Remove-Item -Path ".git/worktrees/issue-<issue_number>" -Recurse -Force -ErrorAction SilentlyContinue }
   if (Test-Path ".git/worktrees/review-pr-<PR_ID>") { Remove-Item -Path ".git/worktrees/review-pr-<PR_ID>" -Recurse -Force -ErrorAction SilentlyContinue }
   git worktree prune
   ```
   *(Note: Removing `.git/worktrees/issue-<issue_number>` or `review-pr-<PR_ID>` clears leftover metadata if Windows read-only locks prevent `git worktree remove`.)*
3. Merge the PR using a standard merge commit (never squash or rebase):
   ```bash
   # Linux (Bash)
   gh pr merge <PR_ID> --merge --delete-branch
   ```
   ```powershell
   # Windows (PowerShell)
   gh pr merge <PR_ID> --merge --delete-branch
   ```
4. Synchronize `main`, delete the local feature branch, register merged classes, and confirm the issue is closed:
   ```bash
   # Linux (Bash)
   git checkout main
   git pull origin main
   git branch -D <headRefName> || true
   godot --headless --editor --quit
   ```
   ```powershell
   # Windows (PowerShell)
   git checkout main
   git pull origin main
   git branch -D <headRefName> 2>$null
   godot --headless --editor --quit
   ```
