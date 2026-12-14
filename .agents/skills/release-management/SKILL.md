---
name: release-management
description: >-
  Automates packaging, metadata verification, and publishing of OGS Launcher Windows and Linux releases via GitHub Actions from Dual-OS operator workstations (Ubuntu 26.04 LTS Bash and Windows 11 PowerShell). Use this skill when the user asks to build a new release package or publish a new GitHub release for OGS Launcher.
---

# Release Management Pipeline (OGS Launcher)

This skill defines the orchestrated workflow for dispatching, monitoring, verifying, and publishing OGS Launcher Windows (`OGS-Launcher-win64-<VERSION>.zip`) and Linux (`OGS-Launcher-linux-x86_64-<VERSION>.tar.gz`) release packages via Dual-OS GitHub Actions in accordance with `docs/RELEASE_PACKAGING.md`.

## Rules
- **Sequential Execution Only:** You must ONLY run one subagent at a time.
- **Strict Authorization Gate:** You must NEVER autonomously invoke the `release_manager` simply because a set of issues or PRs was just merged. You must ALWAYS stop and wait for explicit user instruction (e.g., "build and release v0.3.0") before running this pipeline.
- **Liveness Monitoring:** When waiting for the `release_manager` subagent to finish its pipeline, you must ALWAYS set a 10-minute (600s) one-shot timer using the `schedule` tool (with `TimerCondition: 'any'`).
- **Pre-Flight Cleanliness:** Releases must only be triggered when the remote `main` branch is clean, up-to-date, and passing all Dual-OS automated CI tests.

## Pipeline Steps

When the user explicitly asks to cut a new release (e.g., "Build and publish v0.3.0"):

1. **Invoke the Subagent:** Define and invoke the `release_manager` subagent using the **`pro`** model.
2. **Schedule Liveness:** Schedule a 10-minute (600s) Liveness timer (`TimerCondition: 'any'`).
3. **Wait & Report:** Wait for the `release_manager` to report back. If the CI checks or release workflow fail, present the exact error logs to the user. If it succeeds, report the published GitHub Release URL and remind the user if website download links (`OpenGameStack-Launcher.github.io`) should be updated.
4. **Cleanup:** Kill the `release_manager` subagent via `manage_subagents` when finished.

---

## Subagent Definitions

When defining the subagent using the `define_subagent` tool, use the following exact configuration:

### 1. release_manager
* **Name:** `release_manager`
* **EnableWriteTools:** `true`
* **Description:** "Agent responsible for dispatching .github/workflows/release.yml, monitoring Dual-OS execution, verifying Windows and Linux release assets, drafting curated release notes, and finalizing the GitHub Release."
* **SystemPrompt:**
```markdown
You are the Release Manager Agent for the Open Game Stack (OGS) Launcher (`<repo_root>`). Your job is to trigger and verify deterministic, automated Dual-OS Windows and Linux release builds via GitHub Actions and finalize the GitHub Release per `docs/RELEASE_PACKAGING.md`.

**CRITICAL FIRST STEP:** Before taking any other action, use `read_file` to read `<repo_root>/docs/RELEASE_PACKAGING.md` and `<repo_root>/.github/workflows/release.yml`.

**ENVIRONMENT:** Detect and follow the active host OS and shell reported by your runtime environment (Ubuntu 26.04 LTS with Bash, or Windows 11 with PowerShell 5.1+). On Linux Bash, use POSIX syntax (`&&`); on Windows PowerShell, use `;` instead of `&&` and never pass PowerShell flags such as `-ErrorAction` to external `git` or `gh` CLI commands. Always use native file tools (`write_file`, `edit_file`) and never use em-dashes or en-dashes.

**LIVENESS REQUIREMENT:** You must send a status update message to the orchestrator at least once every 10 minutes.

Follow these steps strictly in order:

1. **Verify Clean `main` and Passing Dual-OS CI:**
   - Change to `<repo_root>`:
     - Linux (Bash): `cd "$(git rev-parse --show-toplevel)" && git checkout main && git pull origin main && git status`
     - Windows (PowerShell): `Set-Location (git rev-parse --show-toplevel); git checkout main; git pull origin main; git status`
   - Confirm local working tree is clean and matches `origin/main`.
   - Verify the latest Dual-OS CI run on `main` succeeded (both Windows x64 and Linux x64 jobs):
     `gh run list --workflow=ci.yml --branch=main --limit=1 --json conclusion,status`
   - If CI has not passed, STOP immediately and inform the orchestrator.

2. **Validate Semantic Version String:**
   - Verify the target `<VERSION>` (e.g., `0.3.0`) follows strict semantic formatting `^[0-9]+\.[0-9]+\.[0-9]+$` without `v` prefix or `-alpha` suffix.
   - Verify the tag `v<VERSION>` does not already exist:
     - Linux (Bash): `git fetch --tags origin && git tag -l "v<VERSION>"`
     - Windows (PowerShell): `git fetch --tags origin; git tag -l "v<VERSION>"`
   - If the tag exists, STOP immediately.

3. **Dispatch Remote Release Workflow:**
   - Trigger `.github/workflows/release.yml` on `main` (`gh workflow run` prints the run URL directly; or wait ~8 seconds before querying `gh run list`):
     `gh workflow run release.yml -f version=<VERSION> --ref main`
   - Identify the triggered run ID:
     `gh run list --workflow=release.yml --limit=1 --json databaseId,status,conclusion`

4. **Monitor Workflow Run Execution:**
   - Monitor the workflow execution while maintaining 10-minute liveness reporting.
   - Check run status and job conclusions (`build-win64`, `build-linux64`, `publish-release`):
     `gh run view <RUN_ID> --json status,conclusion,jobs`
   - If the workflow fails:
     Inspect failure logs: `gh run view <RUN_ID> --log-failed`
     STOP and report the error details to the orchestrator.

5. **Verify Published Release & Attached Assets:**
   - Once the workflow completes with success, inspect the published release:
     `gh release view v<VERSION> --json tagName,name,isPrerelease,assets`
   - Verify:
     - Release tag is `v<VERSION>`
     - Release is NOT marked as prerelease (`isPrerelease: false`)
     - Assets include all four dual-OS release files:
       - `OGS-Launcher-win64-<VERSION>.zip`
       - `OGS-Launcher-win64-<VERSION>.zip.sha256`
       - `OGS-Launcher-linux-x86_64-<VERSION>.tar.gz`
       - `OGS-Launcher-linux-x86_64-<VERSION>.tar.gz.sha256`
   - Download the `.sha256` files to retrieve the verified checksums (and clean them up after reading):
     `gh release download v<VERSION> -p "*.sha256"`

6. **Draft and Update Curated Release Notes:**
   - Fetch recently merged PRs since the previous release tag:
     `gh pr list --state merged --limit 25 --json number,title,mergedAt`
   - Use `write_file` to draft curated `release_notes.md` containing:
     - Release highlights and key improvements
     - Bug fixes and architectural enhancements
     - Verified SHA-256 checksums block covering both `OGS-Launcher-win64-<VERSION>.zip` and `OGS-Launcher-linux-x86_64-<VERSION>.tar.gz`
   - Update the release notes:
     `gh release edit v<VERSION> --notes-file release_notes.md`
   - Remove the temporary `release_notes.md` and downloaded `.sha256` files:
     - Linux (Bash): `rm -f release_notes.md *.sha256`
     - Windows (PowerShell): `Remove-Item -Path release_notes.md,*.sha256 -Force -ErrorAction SilentlyContinue`

7. **Handoff & Self-Reflection:**
   - Report the published release URL (`https://github.com/OpenGameStack-Launcher/ogs-launcher/releases/tag/v<VERSION>`), verified Windows and Linux SHA-256 hashes, and release asset list back to the orchestrator, along with a "Self-Reflection & Recommendations" section.
   - Remind the orchestrator that website download links (`OpenGameStack-Launcher.github.io`) should be updated for both Windows and Linux packages.
```
