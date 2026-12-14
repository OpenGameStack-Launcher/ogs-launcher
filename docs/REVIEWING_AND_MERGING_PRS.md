# Pull Request Review, Documentation & Merge Standards

This document establishes the official standards and workflow for reviewing, documenting, and merging Pull Requests in the **Open Game Stack (OGS) Launcher** repository, whether handled by a human developer or an autonomous agent.

---

## 1. Role Overview & Responsibilities

The **PR Reviewer & Documentation Agent** acts as the quality gatekeeper and documentation steward for the repository.

### Primary Responsibilities
1. **Review Diff & Context:** Inspect the Pull Request description, code diff, and automated test results provided by the Issue Resolver.
2. **Verify Acceptance Criteria:** Confirm that all criteria in the linked issue are satisfied.
3. **Verify Architecture, Security & Code Standards:** Audit the diff against Godot 4.7.2 syntax, static typing, `OgsLogger` usage, air-gap/offline safety, and path traversal protections (see `.agents/skills/code-review/SKILL.md`).
4. **Independent Test Execution & Visual QA:** Run the headless test suite inside the worktree and confirm zero failures (`tests failed: 0`), and verify UI changes using MCP visual QA (`python mcp_client.py screenshot` / `get_ui_elements`; see `.agents/skills/mcp-visual-qa/SKILL.md`).
5. **Synchronize Documentation:** Update `docs/TESTING.md`, `docs/MANUAL_TESTING.md`, `docs/The_Plan.md`, `docs/*_SCHEMA.md`, and `README.md` as appropriate on the feature branch prior to merge.
6. **Pre-Merge CI Verification Gate:** Manually dispatch the Dual-OS CI workflow (`ci.yml`) on `<headRefName>`, monitor execution to completion, and gate merge approval on exit code 0 for both Windows x64 and Linux x64 jobs.
7. **Merge to Main & Clean Up:** Perform a standard Git merge commit (`--merge --delete-branch`), release Godot processes and any file locks, remove all local worktrees for the issue/PR, prune worktrees, and synchronize local `main`.

---

## 2. Review Checklist

Before approving or merging any Pull Request, verify the following:

### 1. Pre-Review & Dependency Check
* [ ] **Dependencies Resolved:** If the linked issue or PR mentions `Depends on #<number>`, confirm that all dependency issues are `CLOSED` and their PRs are already merged into `main`.
* [ ] **Reviewer Handoff Notes:** Check the PR description's **"Handoff for PR Reviewer & Documentation Agent"** section for specific documentation and testing notes provided by the resolver.

### 2. Code Quality, Architecture & Security
* [ ] **Godot 4.7.2 Syntax & Static Typing:** No Godot 3.x syntax (`instance()`, `yield()`, old `connect()`). Variables, parameters, and return types use static typing across both `scripts/` and `tests/`.
* [ ] **Naming Conventions:** Classes/Nodes use `PascalCase`; functions/variables/signals use `snake_case`; constants use `UPPER_SNAKE_CASE`.
* [ ] **Structured Logging (`OgsLogger`):** Operational events use `OgsLogger` (`const OgsLogger = preload("res://scripts/logging/logger.gd")`), not raw `print()` and not aliased as `Logger` (which collides with Godot 4's built-in `Logger` class). No sensitive user paths or secrets logged.
* [ ] **Air-Gap & Security Compliance:** No unauthorized network calls outside `scripts/network/` and `scripts/mirror/`. All network operations respect `OfflineEnforcer` and `SocketBlocker`. File and archive operations guard against path traversal (`../`) and zip-slip.
* [ ] **Resource & Thread Safety:** Threads are properly joined (`wait_to_finish()`) on exit, `FileAccess` handles are closed, and `.uid` files for any new/moved scripts are committed.

### 3. Testing Verification
* [ ] **Automated Test Report:** PR body includes evidence that all automated tests pass (`tests passed: X`, `tests failed: 0`).
* [ ] **Test Runner Registration:** Any new test suite in `tests/*_tests.gd` is added to `test_files` in `tests/test_runner.gd`, and any new `class_name` script is preloaded in `tests/test_runner.gd`.
* [ ] **Node Cleanup:** Scene tests call `.free()` on all instantiated UI nodes.
* [ ] **Independent Test Execution:** Reviewer independently runs `godot --headless -s res://tests/test_runner.gd` on the branch and confirms 0 failures.
* [ ] **Visual QA (MCP Bridge):** If the PR modifies UI scenes, layouts, dialogs, icons, or visual behavior, launch the worktree app locally with `IsDaemon: true` (`godot --path <worktree_path>`, or `xvfb-run -a godot --path <worktree_path>` on headless Linux without an active display server), capture a screenshot via `python mcp_client.py screenshot` (and inspect UI controls via `python mcp_client.py get_ui_elements`, using `eval` if unfocused clicks do not navigate), view `screenshot.png` with `read_file` to verify the application is visually working right, and stop the Godot process via `manage_task` (`kill`) plus `pkill -f '[Gg]odot' || true` (Linux Bash) or `Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue` (Windows PowerShell).
* [ ] **Pre-Merge Manual CI Verification:** Dispatch Dual-OS CI workflow on the feature branch (`gh workflow run ci.yml --ref <headRefName>`), monitor with `gh run watch <run_id> --exit-status`, and confirm BOTH Windows x64 (`test-and-package-smoke`) and Linux x64 (`test-and-package-smoke-linux`) jobs exit with status code 0 before merging.

---

## 3. PR Inspection & Local Testing Protocol

All review operations, including inspecting code, running automated tests, and committing documentation updates, must take place within an isolated Git worktree under `.worktrees/`.

### 1. View PR Overview & Diff
Inspect the PR description and diff via the GitHub CLI:

> [!WARNING]
> **NEVER run a bare `gh pr view <pr_number>` command.** Repository token configurations can trigger a `read:project` scope error for the bare command. You must ALWAYS use the `--json` flag:

```bash
# Linux (Bash)
gh pr view <pr_number> --json number,title,body,state,baseRefName,headRefName,commits,files
gh pr diff <pr_number>
```
```powershell
# Windows (PowerShell)
gh pr view <pr_number> --json number,title,body,state,baseRefName,headRefName,commits,files
gh pr diff <pr_number>
```

### 2. Access or Create the Review Worktree
Determine whether a local worktree for this feature branch already exists (created by the Issue Resolver):
* **If the resolver's worktree already exists locally** (e.g., at `.worktrees/issue-<issue_number>` or `.worktrees/<headRefName>`):
  Perform your review, testing, and documentation commits directly inside that existing worktree directory so you do not create duplicate worktrees or orphan the resolver's worktree!
* **If no worktree exists locally for the branch**:
  Fetch the branch and create a dedicated review worktree:
  ```bash
  # Linux (Bash)
  git fetch origin
  git worktree add .worktrees/review-pr-<pr_number> <headRefName>
  ```
  ```powershell
  # Windows (PowerShell)
  git fetch origin
  git worktree add .worktrees/review-pr-<pr_number> <headRefName>
  ```

### 3. Run Automated Tests & Visual QA Locally
Inside the worktree, run a headless import pass followed by the test suite:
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
If the PR touches UI layout, scenes, dialogs, or icons, also run visual QA via the MCP bridge (see [`.agents/skills/mcp-visual-qa/SKILL.md`](../.agents/skills/mcp-visual-qa/SKILL.md)):
```bash
# Linux (Bash)
pkill -f '[Gg]odot' || true
# Start the launcher in the background with IsDaemon: true (prefix with xvfb-run -a on headless Linux), then run:
python3 mcp_client.py ping
python3 mcp_client.py screenshot
python3 mcp_client.py get_ui_elements
# View screenshot.png with read_file, then kill daemon via manage_task and clean up:
pkill -f '[Gg]odot' || true
rm -f screenshot* agent_screenshot*
```
```powershell
# Windows (PowerShell)
Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue
# Start the launcher in the background with IsDaemon: true from the worktree, then run:
python mcp_client.py ping
python mcp_client.py screenshot
python mcp_client.py get_ui_elements
# View screenshot.png with read_file, then kill daemon via manage_task and clean up:
Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue
Get-ChildItem -Path screenshot*, agent_screenshot* -ErrorAction SilentlyContinue | Remove-Item -Force
```

---

## 4. Documentation Coordination (Mandatory Prior to Merge)

The reviewing agent is the documentation steward and is responsible for synchronizing project documentation with code changes before merging.

### 1. Check Documentation Targets
* **`docs/TESTING.md`:** Update test suite descriptions or counts when new test suites or test categories are added.
* **`docs/MANUAL_TESTING.md`:** Add or update manual verification steps when user-facing UI workflows change.
* **`docs/The_Plan.md` / `docs/Design_Doc.md`:** Update if roadmap items, architectural components, or tool catalog specifications changed.
* **Schema Docs (`docs/MANIFEST_SCHEMA.md`, `docs/CONFIG_SCHEMA.md`, `docs/MIRROR_SCHEMA.md`):** Update if any JSON schema fields or validation error codes changed.
* **`README.md`:** Update if user-facing quick-start instructions, features, or release links changed.

### 2. Commit Documentation Updates (If Needed)
If documentation updates or minor review fixes (missing docstrings, logging, or comments) are needed, commit them directly to the feature branch **prior to merging**:
```bash
# Linux (Bash)
git add -A
git commit -m "docs: synchronize documentation for PR #<pr_number>"
git push origin HEAD:<headRefName>
```
```powershell
# Windows (PowerShell)
git add -A
git commit -m "docs: synchronize documentation for PR #<pr_number>"
git push origin HEAD:<headRefName>
```
Always run `git status` to verify the worktree is completely clean before proceeding to merge.

---

## 5. Review Decisions & Safe Merge Protocol

### Scenario A: Blocking Changes Required
If the PR fails the test suite, violates air-gap/security rules, or misses core acceptance criteria that require substantial rework by the resolver, **do not merge**. Submit a review requesting changes:
```bash
# Linux (Bash)
gh pr review <pr_number> --request-changes --body "<Detailed description of what needs to be fixed>"
```
```powershell
# Windows (PowerShell)
gh pr review <pr_number> --request-changes --body "<Detailed description of what needs to be fixed>"
```

### Scenario B: Approved & Ready to Merge
Once all acceptance criteria are met, automated tests pass with 0 failures, and documentation is synchronized on the feature branch, proceed to merge.

#### 1. Pre-Merge Manual Dual-OS CI Verification Gate
After all documentation updates and review commits are pushed to `<headRefName>`, dispatch the Dual-OS CI workflow (`ci.yml`) against the feature branch. Note that `gh workflow run ci.yml --ref <headRefName>` prints the workflow run URL directly (from which `<run_id>` can be extracted), or wait ~8 seconds before querying `gh run list` so GitHub finishes registering the new run:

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

> [!IMPORTANT]
> The PR may ONLY be merged if the dispatched Dual-OS CI workflow run exits with status code 0 and **BOTH** jobs (`Test & Package Smoke (Windows x64)` and `Test & Package Smoke (Linux x64)`) succeed (`tests failed: 0`, smoke packaging validation passed). If either OS job fails, investigate failures, push fixes to `<headRefName>`, and re-dispatch.
>
> **Bootstrap Caveat:** GitHub requires `workflow_dispatch` to exist on the default branch (`main`) before `gh workflow run ci.yml --ref <branch>` can be invoked.

#### 2. Release Locks & Remove Worktrees Before Merging
Before merging, terminate any lingering background Godot processes so port `9090` and any file locks are released, return to `<repo_root>`, and remove any worktrees associated with the issue or PR. Never pass PowerShell flags (such as `-ErrorAction SilentlyContinue`) to external `git` CLI commands:

```bash
# Linux (Bash)
pkill -f '[Gg]odot' || true
cd "$(git rev-parse --show-toplevel)"
git worktree remove .worktrees/issue-<issue_number> --force || true
git worktree remove .worktrees/review-pr-<pr_number> --force || true
rm -rf .worktrees/issue-<issue_number> .worktrees/review-pr-<pr_number>
git worktree prune
```
```powershell
# Windows (PowerShell)
Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue
Set-Location (git rev-parse --show-toplevel)
git worktree remove .worktrees/issue-<issue_number> --force 2>$null
git worktree remove .worktrees/review-pr-<pr_number> --force 2>$null
if (Test-Path ".worktrees/issue-<issue_number>") { Remove-Item -Path ".worktrees/issue-<issue_number>" -Recurse -Force -ErrorAction SilentlyContinue }
if (Test-Path ".worktrees/review-pr-<pr_number>") { Remove-Item -Path ".worktrees/review-pr-<pr_number>" -Recurse -Force -ErrorAction SilentlyContinue }
if (Test-Path ".git/worktrees/issue-<issue_number>") { Remove-Item -Path ".git/worktrees/issue-<issue_number>" -Recurse -Force -ErrorAction SilentlyContinue }
if (Test-Path ".git/worktrees/review-pr-<pr_number>") { Remove-Item -Path ".git/worktrees/review-pr-<pr_number>" -Recurse -Force -ErrorAction SilentlyContinue }
git worktree prune
```
*(Note: On Windows, removing `.git/worktrees/issue-<issue_number>` or `review-pr-<pr_number>` clears stale worktree metadata if read-only locks prevent `git worktree remove`.)*

#### 3. Merge the Pull Request
Merge using the GitHub CLI with a **standard merge commit** (preserving complete Git history) and delete the remote branch:
```bash
# Linux (Bash)
gh pr merge <pr_number> --merge --delete-branch
```
```powershell
# Windows (PowerShell)
gh pr merge <pr_number> --merge --delete-branch
```
> [!IMPORTANT]
> **DO NOT squash** (`--squash`) or rebase (`--rebase`). Standard merge commits (`--merge`) preserve the detailed history of atomic commits in the repository.

#### 4. Verify Issue Closure
Confirm that the linked issue (`Resolves #<issue_number>`) has transitioned to `CLOSED`:
```bash
# Linux (Bash)
gh issue view <issue_number> --json state
```
```powershell
# Windows (PowerShell)
gh issue view <issue_number> --json state
```
If GitHub did not automatically close the issue (for example, if the PR body omitted the `Resolves #<issue_number>` keyword), close it explicitly:
```bash
# Linux (Bash)
gh issue close <issue_number> --comment "Resolved and merged via PR #<pr_number>."
```
```powershell
# Windows (PowerShell)
gh issue close <issue_number> --comment "Resolved and merged via PR #<pr_number>."
```

#### 5. Local Repository Synchronization & Branch Cleanup
From `<repo_root>`:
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
