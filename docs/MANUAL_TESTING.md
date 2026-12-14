# Manual Testing Guide

## Overview

This guide documents comprehensive manual testing of the OGS Launcher across two deployment scenarios:
1. **Editor-Mode Testing** — Testing within the Godot editor (main.tscn) for rapid feedback
2. **Installed-Build Testing** — Testing an exported OGS Launcher binary to verify production packaging

These tests verify user-facing functionality that complements the automated test suite and uncover issues that only occur in real execution environments.

## Test Philosophy

- **Editor Mode:** Rapid iteration, quick hypothesis testing, component isolation
- **Installed Mode:** Real-world usage patterns, packaging validation, user experience verification
- **Progressive Disclosure:** Each test builds on previous findings; report blockers immediately before proceeding to the next test

## Sample Projects

Two sample projects are provided in `samples/` for testing:

| Sample | Purpose | Config | Structure |
|--------|---------|--------|-----------|
| **sample_project** | Development/linked-mode testing | force_offline=false | Tools expected in library (missing state) |
| **sample_project_sealed** | Sealed/air-gapped project testing | force_offline=true | Tools physically embedded in project |

Both samples include an `ogs_stack.json` manifest; see each sample's `ogs_stack.json` for the exact pinned tool versions used in that scenario.

---

# PART A: EDITOR-MODE TESTING

## Prerequisites (Editor Mode)

- OGS Launcher running in Godot editor (F5 or Run Scene on main.tscn)
- Two sample projects available in `samples/` directory
- Output console visible for error messages
- Fresh state: clean library directory for consistent results

### Achieving Fresh State (Before Starting Tests)

To ensure a clean slate for testing, delete all persistent launcher data:

**IMPORTANT:** Back up any existing projects, tools, or settings you want to keep before deleting data. Fresh-state cleanup is destructive and cannot be undone.

**NOTE ON AUTOMATED TESTS:** The automated test suite uses a completely isolated test library (`%LOCALAPPDATA%\OGS_TEST\Library`) and does not affect your production data at `%LOCALAPPDATA%\OGS`. You can safely run automated tests at any time without impacting manual testing data. See [TESTING.md](TESTING.md#test-library-isolation) for details.

**Option A: Using PowerShell (Recommended)**
```powershell
# Remove all OGS launcher data
Remove-Item -Path "$env:LOCALAPPDATA\OGS" -Recurse -Force -ErrorAction SilentlyContinue

# Verify deletion
if (-not (Test-Path "$env:LOCALAPPDATA\OGS")) {
    Write-Host "✓ Fresh state achieved: OGS directory removed"
} else {
    Write-Host "✗ Failed to remove OGS directory"
}
```

**Option B: Using File Explorer (Manual)**
1. Open File Explorer
2. Press Ctrl+L and paste: `%LOCALAPPDATA%\OGS`
3. If the `OGS` folder exists, delete it entirely
4. Close File Explorer

**Option C: Inside Godot Editor**
1. In Godot, open the Output panel for logs
2. Use PowerShell or File Explorer to delete `%LOCALAPPDATA%\OGS`
3. Confirm the onboarding wizard appears on next launch

### Verifying Fresh State

After cleanup, verify the fresh state is achieved:

**In PowerShell:**
```powershell
# Confirm directories don't exist
$ogsPath = "$env:LOCALAPPDATA\OGS"
if (Test-Path $ogsPath) {
    Write-Host "OGS directory still exists (not clean)"
} else {
    Write-Host "✓ Clean: No OGS directory"
}
```

**In Godot Editor:**
- Press F5 to start the launcher
- Onboarding wizard **must** appear (indicates first-run detection working)
- If no wizard appears, fresh state was not achieved

**After First Launch:**
```powershell
# Check that launcher created default structure
dir "$env:LOCALAPPDATA\OGS\"
# Should show: Library, logs, ogs_launcher_settings.json, ogs_wizard_complete.txt
```

### Editor Test 1: Launcher Startup & Onboarding

**Objective:** Verify that the launcher starts without errors and displays the onboarding wizard with brand visuals, starter stack preview card, and unified action buttons on first run.

**Steps:**
1. Delete `%LOCALAPPDATA%\OGS` (or delete `%LOCALAPPDATA%\OGS\ogs_wizard_complete.txt`) to simulate first run
2. Press F5 or click Run Scene on main.tscn
3. Observe the launcher window and the `OnboardingWizardDialog`:
   - Confirm dialog dimensions are spacious (560x420, min 540x380) without text clipping or scrollbars
   - Verify BrandHeader row displays the 48x48 OGS logo (`res://Images/logo.png`) alongside "Welcome to Open Game Stack" (18px typography)
   - Verify "Default Starter Stack" card displays subtitle and 6 tool preview items with icons and labels (Godot, Blender, GIMP, Audacity, Krita, VSCodium)
   - Verify action buttons are unified on a single horizontal footer row: "Skip for Now" (SecondaryButton style, 130x36) and "Start" (PrimaryButton style, 130x36)
   - Confirm default AcceptDialog OK button is hidden
4. Test "Start" initialization:
   - In the onboarding wizard, click **Start**
   - Wait for the wizard to close and the main window to remain open
   - Verify `%LOCALAPPDATA%\OGS` exists and contains `Library\godot\4.7.2`, `Library\blender\4.2`, and `ogs_wizard_complete.txt`
5. Test "Skip for Now" workflow (Optional verification):
   - Delete `%LOCALAPPDATA%\OGS\ogs_wizard_complete.txt`
   - Run the launcher scene again
   - When the onboarding wizard appears, click **Skip for Now**
   - Confirm wizard closes immediately, `%LOCALAPPDATA%\OGS\ogs_wizard_complete.txt` is recreated, and no errors occur

**Expected Results:**
- ✅ Launcher window appears without errors
- ✅ Scene tree loads with no "Parse Error" or compilation failures
- ✅ Sidebar panel displays dedicated dark surface styling with a 1px right border separating navigation from page content
- ✅ Brand header displays 32x32 OGS logo and "OGS Launcher" title separated from navigation buttons by an HSeparator
- ✅ Navigation buttons (Projects, Tools, Settings) visible with Projects highlighted as active (elevated background with 3px primary blue accent border)
- ✅ Projects page is default/active
- ✅ Sidebar footer displays global connectivity status indicator ("● Online" / "● Offline") and launcher version label ("v0.3.0")
- ✅ Onboarding wizard appears with brand logo, starter stack preview card (6 tools), and unified footer buttons
- ✅ Default AcceptDialog OK button and container are hidden
- ✅ Clicking **Start** initializes default stack directories (`godot\4.7.2`, `blender\4.2`), writes `ogs_wizard_complete.txt`, and closes dialog
- ✅ Clicking **Skip for Now** marks wizard complete, writes `ogs_wizard_complete.txt`, and closes dialog without creating tool directories
- ✅ Output console shows no SCRIPT ERROR messages

**Pass Criteria:**
- Launcher starts cleanly
- UI is responsive and no error dialogs block the main window
- Onboarding wizard visuals, preview card, and unified buttons render cleanly without clipping
- Onboarding wizard completes and creates expected files when **Start** or **Skip for Now** is clicked
- OGS data folder is created with expected files

**If test fails:**
- Check Godot Output panel for parser/script errors
- Verify all required nodes exist in main.tscn
- Confirm ogs_config.json and ogs_stack.json schemas in samples are valid

---

### Editor Test 1.1: Application Startup Tools Discovery and Connectivity Verification

**Objective:** Verify that launching OGS Launcher with an active internet connection immediately updates the sidebar connectivity indicator to "● Online" on the initial Projects page, and verify that launching offline retains "● Offline" while still discovering all locally installed tools on the Tools page.

**Scenario A: Online Startup Verification**
1. Ensure the workstation has active internet connectivity.
2. Launch OGS Launcher (run `main.tscn` or execute launcher binary).
3. Observe the bottom-left sidebar status indicator (`SidebarStatusLabel`) on the initial Projects page without clicking anything.
4. Verify that the indicator updates to **"● Online"** in green accent text upon background connectivity verification.
5. Click **"Tools"** in the sidebar.
6. Verify that the Tools page displays immediately with populated tab badges (e.g. `Installed (X)` and `Download (Y)`) without triggering duplicate network requests or stalling the UI.

**Scenario B: Offline Startup Verification**
1. Disconnect network connectivity (or simulate offline mode).
2. Launch OGS Launcher.
3. Observe the bottom-left sidebar status indicator (`SidebarStatusLabel`) on the initial Projects page.
4. Verify that the indicator displays **"● Offline"** in amber text.
5. Click **"Tools"** in the sidebar.
6. Verify that the **Installed** tab immediately lists all locally installed tools found in the Central Library (`%LOCALAPPDATA%\OGS\Library`).

**Expected Results:**
- [x] Connected startup displays "● Online" in green on the default Projects page without requiring navigation.
- [x] Navigating to Tools page reuses preloaded catalog data smoothly without redundant network fetches.
- [x] Offline startup displays "● Offline" and populates locally installed tools from disk into categorized buckets on the Installed tab.
- [x] Application exit cleans up in-flight HTTP requests without crashes or memory leaks.

**Pass Criteria:**
- Startup connectivity check is non-blocking and accurate.
- Local tools are scanned and visible even in offline mode.

**If test fails:**
- Verify `main.gd._ready()` calls `tools_controller.check_connectivity.call_deferred()` and `tools_controller.refresh_tool_list.call_deferred()`.
- Verify `ToolsController._scan_installed_tools()` runs in `_init()`.
- Check Godot Output panel for network request or parsing errors.

---

### Editor Test 2: Projects Page - Add sample_project (Development)

**Objective:** Verify that adding a development project to the Project Library shows missing tools with visual indicators and click-through navigation.

**Steps:**
1. Close onboarding wizard (if still visible)
2. On Projects page, click **"Add Local Project"**
3. In folder picker, navigate to `samples/sample_project/`
4. Click **"Add Project"** in the picker
5. Observe tools list, visual indicators, button states, and status labels

**Expected Results:**
- ✅ "Stack Toolchain" section header label renders directly above the tools list in 18px cyan accent typography
- ✅ Tools list populates with two entries: "Godot v4.7.2" and "Blender v4.5.7", each displaying its 20x20 tool icon
- ✅ Missing tools show explicit warning indicator: "⚠️ Missing (Available in Tools)"
- ✅ Hovering over missing tool shows tooltip: "Tool is not installed. This tool can be downloaded from the Tools page."
- ✅ "Seal for Delivery" button appears but is **disabled** (with reason: missing tools)
- ✅ Status label shows: "Manifest loaded. 2 tool(s) missing - visit Tools page to download."
- ✅ "Offline" label shows: "Offline Mode: Disabled" (since force_offline=false in config)
- ✅ No errors in Output console

**Pass Criteria:**
- Project is added to Project Library and selected automatically
- Visual indicators correctly show missing tool status
- Seal button disabled due to missing tools
- Offline status correctly reflects config state

**If test fails:**
- Verify sample_project/ogs_stack.json is valid JSON
- Check if sample_project/ogs_config.json exists; if not, confirm defaults apply
- Look for path resolution errors in console
- Verify ToolsController has loaded repository.json successfully

---

### Editor Test 3: Projects Page - Add sample_project_sealed (Sealed/Air-Gapped)

**Objective:** Verify that sealed projects display offline enforcement and expected UI state even with missing tools.

**Steps:**
1. On Projects page, click **"Add Local Project"**
2. In folder picker, navigate to `samples/sample_project_sealed/`
3. Click **"Add Project"** in the picker
4. Observe offline status, tool indicators, and button states

**Expected Results:**
- ✅ "Stack Toolchain" section header label renders directly above the tools list in 18px cyan accent typography
- ✅ Tools list populates with "Godot v4.7.2" and "Blender v4.5.7", each displaying its 20x20 tool icon
- ✅ Missing tools show explicit unavailable indicator: "❌ Unavailable in Repository"
- ✅ Hovering over missing tool shows tooltip: "Tool is not installed and is not available in the active repository."
- ✅ "Seal for Delivery" button remains **disabled** (tools missing from library)
- ✅ Status label shows: "Manifest loaded. 2 tool(s) missing - offline mode prevents downloads."
- ✅ "Offline" label shows: **"Offline Mode: Forced (force_offline=true)"** in distinctive color (red text)
- ✅ No online-only features in UI (if any implemented)

**Pass Criteria:**
- Sealed project config properly read and enforced
- Offline status clearly indicates force_offline state
- Tool indicators correctly show unavailable state (red X) in offline mode

---

### Editor Test 3.1: Projects Page - Add Tool / Remove Tool Flow

**Objective:** Verify tool-management controls update `ogs_stack.json` reliably using the Add Tool list dialog, displaying toolchain icons, installation status tags, tooltips, and balanced button sizing.

**Steps:**
1. Select a project in Project Library (for example `samples/sample_project`)
2. Click **"Add Tool"**
3. Confirm dialog opens with a selectable list of candidate tool/version entries
4. Verify each tool option displays its 20x20 tool icon (e.g., Blender, GIMP, Godot, Krita, VSCodium) with graceful fallback for unknown tools
5. Verify candidate items display clear installation status tags (`✓ Installed` or `⬇ Available for Download`)
6. Hover over candidate items and verify tooltips describe whether the tool is in the Central Library or requires download
7. Verify dialog footer action buttons maintain balanced sizing (180x36 for confirmation action button and 100x36 for Cancel button)
8. Select one tool and click **"Add Tool"**
9. Verify tools list refreshes immediately and includes the new entry
10. Select a tool row in the project toolchain list and click **"Change Version"**
11. Verify the Change Version dialog displays 20x20 icons, installation status badges, tooltips, and balanced button dimensions
12. Close dialog, select a tool row, then click **"Remove Tool"**
13. Verify tools list refreshes immediately and removed entry is gone

**Expected Results:**
- ✅ Add Tool dialog opens consistently across repeated opens
- ✅ Candidate tool options display 20x20 tool icons and clear status tags (`✓ Installed` vs `⬇ Available for Download`)
- ✅ Candidate items display informative tooltips indicating library presence
- ✅ Dialog footer buttons render at balanced dimensions (180x36 confirm, 100x36 cancel) without stretching across the full footer width
- ✅ Add Tool uses a list-style selector and supports single selection
- ✅ Added tools persist to the project manifest and remain after app restart
- ✅ Change Version dialog preserves icon rendering, status badges, and balanced button sizing
- ✅ Remove Tool updates the project manifest and UI immediately
- ✅ Status label reflects success/failure states clearly

**Pass Criteria:**
- Add Tool and Remove Tool workflows are stable across multiple operations
- Project tools list and `ogs_stack.json` stay in sync after each action

**If test fails:**
- Check sample_project_sealed/ogs_config.json has force_offline=true
- Verify OfflineEnforcer.apply_config() is called during project load
- Confirm offline status label is wired to display force_offline state
- Verify tool indicators check offline state before showing availability

---

### Editor Test 3.2: Projects Page - Project Explorer Folder Pruning and Launchable File Tree

**Objective:** Verify that Project Explorer prunes non-relevant directories and displays only direct tool folders and launchable files.

**Steps:**
1. Select a project in the Project Library (e.g. `samples/sample_project`).
2. Inspect the Project Explorer tree view on the right side of the Projects page.
3. Verify that dot-prefixed directories (e.g. `.git`, `.godot`, `.worktrees`, `.github`, `.vscode`) do not appear in the tree.
4. Verify that non-relevant folders (such as `docs`, `scripts`, or empty custom folders) containing no launchable files are excluded from the tree.
5. Verify that direct tool folders (`gimp`, `blender`, `krita`, `audacity`, `godot`, `game`) and their ancestor directories (e.g. `assets`, `2D`, `3D`, `Audio`) remain visible even when empty.
6. Verify that files recognized by FileTypeMapper (`project.godot`, `.xcf`, `.blend`, `.kra`, `.aup3`) are visible and selectable in the tree.
7. Right-click a folder or file to confirm the context menu ("Open in File Explorer") appears.
8. Click "Open in File Explorer" and verify the target path opens in your desktop file manager.

**Expected Results:**
- [x] Dot-prefixed directories are skipped and never rendered in the tree.
- [x] Non-relevant folders containing only source files (.gd), documentation (.md), or empty directories are pruned.
- [x] Direct tool folders and their ancestors remain visible even when empty.
- [x] Only launchable files recognized by FileTypeMapper appear in the explorer.
- [x] Right-click context menu opens cleanly and launches the file manager at the selected path.

**Pass Criteria:**
- Project Explorer shows a clean, pruned tree without non-relevant folders or dot directories.
- Direct tool folders and launchable files are accessible and selectable.
- Context menu operates properly.

**If test fails:**
- Verify `scripts/projects/project_explorer.gd` filtering methods (`_has_relevant_content`, `_is_launchable_file`).
- Check Godot Output panel for errors during directory traversal.

---

### Editor Test 3.3: Projects Page - Project Explorer Tool Icons Display

**Objective:** Verify that Project Explorer displays 20px tool icons beside launchable files and direct tool folders, while keeping container folders icon-free.

**Steps:**
1. Select a project in the Project Library (e.g. `samples/sample_project`).
2. Inspect the Project Explorer tree view on the right side of the Projects page.
3. Observe direct tool folders (such as `blender`, `gimp`, `krita`, `audacity`, `godot`, or `game`).
4. Observe launchable files (such as `project.godot`, `.blend`, `.xcf`, `.kra`, or `.aup3`).
5. Observe container folders (the root folder, `assets`, `2D`, `3D`, `Audio`, or subfolders inside a tool folder).
6. Verify that launchable files display the corresponding tool icon (`res://Images/tools/`) scaled to a max width of 20 pixels.
7. Verify that direct tool folders display the corresponding tool icon scaled to a max width of 20 pixels.
8. Verify that container folders and subfolders display no application icon (null icon).

**Expected Results:**
- [x] Launchable files display appropriate tool icons (Godot, Blender, Krita, Audacity, GIMP) at 20px width.
- [x] Direct tool folders display appropriate tool icons at 20px width.
- [x] Root project folder, intermediate folders (assets, 2D, 3D, Audio), and nested subfolders display no tool icon.
- [x] Icons are crisp and properly proportioned without disrupting row heights.

**Pass Criteria:**
- Tool icons render beside recognized launchable files and direct tool folders.
- Container folders have no icon.
- Tree layout remains neat and fully usable.

**If test fails:**
- Verify `scripts/projects/project_explorer.gd` icon mapping (`TOOL_ICON_PATHS`), sizing (`ICON_MAX_WIDTH`), and `_get_tool_icon()`.
- Ensure tool icon PNG files in `res://Images/tools/` are present and valid textures.

---

### Editor Test 3.4: Projects Page - Selecting and Removing Missing Tools in Project Details

**Objective:** Verify that single-clicking an uninstalled or missing tool in Project Details selects the row and enables "Remove Tool" and "Change Version" without navigating away from the Projects page, while double-clicking or launching triggers download navigation to the Tools page.

**Steps:**
1. Select a project in Project Library that has at least one missing tool indicated by a warning triangle (e.g. `Blender v4.2 ⚠️`) or red X.
2. Under the Project Details tab, locate the tools list (`ProjectToolsList`).
3. Single-click the missing tool row.
4. Verify that the tool row becomes selected (highlighted) and the active view remains on the Projects page without switching to the Tools page.
5. Verify that both the "Remove Tool" and "Change Version" buttons become enabled.
6. Verify that any previous selection in the Project Explorer tree is cleared (mutual deselection).
7. Click the "Launch Selected Tool" button with the missing tool still selected.
8. Verify that the status label updates to indicate the tool is not installed, and the view navigates to the Tools page to download it.
9. Return to the Projects page, single-click the missing tool row again, then click "Remove Tool".
10. Confirm that the tool is removed from the project manifest and the tools list refreshes immediately.

**Expected Results:**
- [x] Single-clicking a missing tool row selects the item without triggering navigation to the Tools page.
- [x] "Remove Tool" and "Change Version" action buttons are enabled when the missing tool row is selected.
- [x] Mutual deselection clears the Project Explorer selection when a tool row is clicked.
- [x] Clicking "Launch Selected Tool" on a missing tool updates the status message and navigates to the Tools page.
- [x] Double-clicking an uninstalled tool row directly navigates to the Tools page.
- [x] "Remove Tool" successfully removes the selected missing tool from `ogs_stack.json`.

**Pass Criteria:**
- Missing tools can be selected, reconfigured, or removed directly from Project Details without unintended view switching.
- Double-clicking or launch actions guide the user cleanly to the Tools page.

**If test fails:**
- Verify `ProjectsController._on_tool_item_clicked()` calls `_on_tool_item_selected()` and does not emit `tool_view_requested`.
- Verify `ProjectsController._update_tool_action_buttons()` checks valid `_selected_tool_index` regardless of installation status.
- Verify `ProjectsController._on_launch_tool_pressed()` checks `_is_tool_installed()` and emits `_emit_tool_view_request()`.

---

### Editor Test 3.5: Projects Page - Decoupled Project Library Selection and Navigation

**Objective:** Verify that single-clicking a project in the Project Library selects the project and enables library action buttons without navigating away from Tab 0 (Project Library), while double-clicking or clicking "Open Project" navigates to Tab 1 (Project Details).

**Steps:**
1. Navigate to the Projects page and ensure at least one project is registered in the Project Library (e.g. `samples/sample_project`).
2. Verify that Tab 0 ("Project Library") is the active tab.
3. Single-click a project entry in the project list.
4. Verify that the project entry is highlighted, the title of Tab 1 updates to the project's stack name, and the active view remains on Tab 0 ("Project Library").
5. Verify that "Open Project" and "Remove Project" buttons in the action row are enabled.
6. Click the "Open Project" button.
7. Verify that the view navigates to Tab 1 ("Project Details").
8. Switch back to Tab 0 ("Project Library").
9. Double-click the project entry in the project list.
10. Verify that the view navigates directly to Tab 1 ("Project Details").
11. Switch back to Tab 0 ("Project Library"), click "Remove Project", and confirm removal until all projects are removed from the library.
12. Verify that "Open Project" and "Remove Project" buttons are disabled when the library is empty.

**Expected Results:**
- [x] Single-clicking a project selects it without switching away from Tab 0.
- [x] Tab 1 header updates to reflect the selected project's stack name.
- [x] "Open Project" and "Remove Project" action buttons are enabled upon project selection.
- [x] Clicking "Open Project" navigates to Tab 1 ("Project Details").
- [x] Double-clicking a project in the list navigates to Tab 1 ("Project Details").
- [x] Action row buttons are disabled when no project is selected or when the library is empty.

**Pass Criteria:**
- Project selection and tab navigation are cleanly decoupled.
- Users can access Remove Project directly from Tab 0 without premature navigation.

**If test fails:**
- Verify `ProjectsController._select_project()` does not alter `projects_tabs.current_tab`.
- Verify `ProjectsController._on_open_project_pressed()` and `_on_project_activated()` call `_open_selected_project_tab()`.
- Verify `_enable_project_action_buttons()` and `_disable_project_action_buttons()` update button states properly.

---

### Editor Test 3.6: Projects Page - Hierarchy Reorganization, Tab Separation, and Compact Status Bar

**Objective:** Verify that the Projects page hierarchy separates library-level creation actions from selected-project controls, positioning `ProjectsTabs` directly beneath the page title, placing `ProjectsControls` in the Project Library tab, displaying `ProjectsStatusBar` inside Project Details, and housing `LaunchButton` and `SealButton` side-by-side.

**Steps:**
1. Launch the launcher and navigate to the Projects page.
2. Confirm `ProjectsTabs` sits directly underneath the `Projects` page title without any intervening toolbar or status bar.
3. On Tab 0 ("Project Library"), confirm that the creation toolbar ("Add Local Project", "Add Remote Project", "New Project") renders at the top of the tab directly above `ProjectSearchLineEdit`.
4. Confirm that the status bar and offline pill badge do NOT appear on Tab 0 ("Project Library").
5. Confirm that the bottom action row in `Project Library` contains only "Open Project" and "Remove Project" (with no "Seal for Delivery" button).
6. Switch to Tab 1 ("Project Details") by double-clicking a project or clicking "Open Project".
7. Confirm that the creation toolbar ("Add Local Project", "Add Remote Project", "New Project") does NOT appear on Tab 1 ("Project Details").
8. Confirm that `ProjectsStatusBar` is rendered as the first child at the top of `Project Details` directly above `ProjectDetailsTabs` as a compact horizontal panel container (`PanelContainer`) with an inner `HBoxContainer`.
9. Verify the status message ("Status: ...") and offline pill badge in the status bar across states (idle prompt, missing tools, forced offline, offline mode, ready, error).
10. Inspect the nested sub-tabs in Tab 1 ("Project Details"): confirm that `ProjectDetailsTabs` houses three dedicated sub-tabs (`Toolchain`, `Explorer`, and `Policy`), with `LaunchButton` at the bottom of `Toolchain`, `ExplorerLaunchButton` at the bottom of `Explorer`, and `SealButton` ("Seal for Delivery") at the bottom of `Policy`.

**Expected Results:**
- [x] `ProjectsTabs` sits directly underneath the `Projects` page title.
- [x] "Add Local Project", "Add Remote Project", and "New Project" buttons render only in the `Project Library` tab header.
- [x] Status bar and offline pill render only in the `Project Details` tab header.
- [x] Project Library bottom action row contains only "Open Project" and "Remove Project".
- [x] `ProjectDetailsTabs` provides dedicated sub-tabs (`Toolchain`, `Explorer`, `Policy`) with co-located action buttons (`LaunchButton`, `ExplorerLaunchButton`, `SealButton`).
- [x] Semantic status colors distinguish Ready (green), Warning (amber), Error (red), and Neutral (muted) clearly.
- [x] Offline pill badges clearly indicate Disabled (neutral/slate), Enabled (amber), and Forced (high-contrast red).

**Pass Criteria:**
- Projects page hierarchy cleanly separates library management from selected project controls.
- Status bar, toolbar, and action buttons render without clipping, overlapping, or visual clutter.
- Visual colors and styling accurately communicate environment readiness and offline policy.

**If test fails:**
- Verify `ProjectsStatusBar` panel container and `HBoxContainer` hierarchy in `main.tscn`.
- Check `ProjectsController._classify_status_severity()` keyword matching and color modulation.
- Verify `ProjectsController._update_offline_status()` pill `StyleBoxFlat` creation and color assignment.

---

### Editor Test 3.7: Projects Page - Structured Project Cards and Tool Badges

**Objective:** Verify that project entries in the Project Library render as dedicated structured project cards with distinct dark card backgrounds, prominent cyan selection borders, visual typography hierarchy, and canonical tool badge pills.

**Steps:**
1. Launch the launcher and navigate to the Projects page.
2. Confirm Tab 0 ("Project Library") is active.
3. Observe the rendered project list in `CustomItemList`:
   - Verify each project renders as a distinct card with a dark resting surface (`Color(0.14, 0.16, 0.20)`) bounded by a subtle 1px border (`Color(0.22, 0.26, 0.32)`), cleanly differentiated from surrounding action buttons.
   - Verify the visual hierarchy within each card: a 16px high-contrast title, tool badges aligned to the right, and a 12px muted path below (`Color(0.65, 0.70, 0.75)`).
4. Inspect the tool badges on the right side of each project card:
   - Verify tools display canonical names via `ToolCategoryMapper` (e.g. `Godot 4.7.2`, `GIMP 3.2.4`, `Blender 4.2`).
   - If a project has more than 2 tools, verify an overflow badge pill renders (e.g. `+1 more`, `+2 more`).
   - If a project has no tools, verify a subtle `No tools` pill badge renders.
5. Hover over unselected project cards:
   - Verify hover state displays a subtle background highlight (`Color(0.16, 0.19, 0.24)`) and lighter border without layout jump.
6. Click to select a project card:
   - Verify the selected card displays an elevated dark background (`Color(0.18, 0.22, 0.28)`) and a prominent 2px cyan accent border (`Color(0.35, 0.68, 0.95)`).
   - Verify other project cards remain unselected.
7. Test disabled card behavior (if applicable):
   - Verify disabled project cards dim title and path contrast cleanly.

**Expected Results:**
- [x] Project entries render as dedicated card surfaces rather than generic buttons.
- [x] Selected card features an elevated dark surface with a high-contrast 2px cyan accent border.
- [x] Typography hierarchy separates 16px title from 12px secondary path.
- [x] Canonical tool badge pills display tool names and versions with clean overflow pills for 3+ tools.
- [x] Hover and selection states give immediate, clear visual feedback.

**Pass Criteria:**
- Project Library presents a clean, modern card-based layout.
- Tool badges format canonical names and overflow counts accurately.
- Selection contrast is immediately visible across both dark backgrounds and light monitors.

**If test fails:**
- Verify `CustomItemList._create_card()` structure and `StyleBoxFlat` theme overrides.
- Verify `CustomItemList._populate_badges()` tool parsing and overflow pill logic.
- Verify `ProjectsController._summarize_tools()` canonical mapping via `ToolCategoryMapper`.

---

### Editor Test 3.8: Projects Page - Search Filtering and Empty-State Views

**Objective:** Verify that the Project Library search filter bar filters projects case-insensitively across stack name, path, and tool attributes, preserves accurate selection and activation mapping, and displays dedicated empty states with guided action triggers.

**Steps:**
1. Launch the launcher and navigate to the Projects page.
2. Ensure at least two or three projects are registered in the Project Library (e.g., `samples/sample_project` and other test projects).
3. Confirm Tab 0 ("Project Library") is active.
4. Locate the `ProjectSearchLineEdit` search filter bar at the top of the Project Library container with placeholder text `"Filter projects by name, path, or tool..."`.
5. Enter a search query matching a project display name (e.g. `Sample`):
   - Verify only matching projects are displayed in the project list.
   - Verify non-matching projects are hidden.
6. Enter a query matching a tool ID or canonical tool name (e.g. `godot`, `gimp`, `4.7.2`):
   - Verify projects configuring that tool are displayed with their tool badges.
7. Enter a query matching a path fragment (e.g. folder name or drive letter):
   - Verify projects with matching paths are displayed.
8. With filtered search results displayed, click to select a matching project card:
   - Verify the selected card is highlighted with a 2px cyan border.
   - Verify the title of Tab 1 updates to the selected project's stack name.
   - Verify action buttons ("Open Project", "Remove Project") are enabled.
9. Double-click the filtered project card (or click "Open Project"):
   - Verify navigation switches to Tab 1 ("Project Details") displaying the correct project.
10. Return to Tab 0 ("Project Library") and enter a query that matches zero projects (e.g. `nonexistent_query_xyz`):
    - Verify `ProjectsList` is hidden.
    - Verify `EmptyLibraryState` is displayed with header `"No Projects Match Filter"` and descriptive text.
    - Verify the `"Clear Filter"` button is visible.
    - Verify the status bar displays `"Status: No projects match your filter."`.
11. Click the `"Clear Filter"` button (or click the LineEdit clear icon `X`):
    - Verify the search bar text is cleared.
    - Verify `EmptyLibraryState` is hidden and all tracked projects are restored in `ProjectsList`.
12. (Optional: Zero Tracked Projects Empty State) Remove all tracked projects from the library:
    - Verify `EmptyLibraryState` displays with header `"No Projects Tracked"`.
    - Verify guided onboarding buttons (`New Project`, `Add Local Project`, `Add Remote Project`) are visible.

**Expected Results:**
- [x] Search filter bar accepts text and filters project cards dynamically on each keystroke.
- [x] Filtering works case-insensitively across stack name, file path, and tool IDs/versions.
- [x] Selecting and activating filtered cards maps accurately to the corresponding project.
- [x] Zero filter matches display the "No Projects Match Filter" message with a working "Clear Filter" button.
- [x] Zero tracked projects display the "No Projects Tracked" view with guided action buttons.

**Pass Criteria:**
- Search filtering is responsive and accurate across all project attributes.
- Empty states provide clear feedback and functional recovery triggers.

**If test fails:**
- Verify `ProjectsController._matches_search_filter()` query logic and attribute extraction.
- Verify `ProjectsController._filtered_indices` mapping on selection and activation.
- Verify `EmptyLibraryState` visibility toggling and button wiring in `_refresh_projects_list()`.

---

### Editor Test 3.9: Projects Page - Stack Toolchain Section Header, Tool Icons, and Status Labels

**Objective:** Verify that the Project Details tab renders the "Stack Toolchain" section header, uniform 20x20 tool icons, explicit status labels (Installed, Missing, Unavailable), and informative status tooltips.

**Steps:**
1. Launch the launcher and navigate to the Projects page.
2. Select a project in the Project Library (e.g. `samples/sample_project`) and switch to Tab 1 ("Project Details") by double-clicking or clicking "Open Project".
3. Verify that the "Stack Toolchain" section header (`ToolchainHeaderLabel`) is rendered directly above `ProjectToolsList` with 18px font size and cyan accent color (`Color(0.45, 0.8, 1, 1)`).
4. Inspect the tool items in `ProjectToolsList`:
   - Verify standard tool entries (Godot, Blender, GIMP, Git, Krita, Audacity, VSCodium) display their corresponding 20x20 icon loaded from `res://Images/tools/`.
   - Verify unknown or custom tool IDs fall back cleanly to null icon without errors.
   - Verify tool icons render at a uniform 20x20 size (`fixed_icon_size = Vector2i(20, 20)`).
5. Inspect the status indicator text appended to each tool item:
   - Installed tools: display `✓ Installed`.
   - Missing tools available in repository: display `⚠️ Missing (Available in Tools)`.
   - Missing tools not in repository (or in offline mode): display `❌ Unavailable in Repository`.
6. Hover over each tool item and inspect its tooltip:
   - Installed tools: verify tooltip explains `<Tool> v<Version> is installed and ready to launch.` (including configured tool path if present).
   - Missing tools: verify tooltip explains `<Tool> v<Version> is not installed. This tool can be downloaded from the Tools page.` (or indicates unavailable in repository).
7. Double-click an uninstalled tool item:
   - Verify that double-clicking emits `tool_view_requested` and navigates cleanly to the Tools page.

**Expected Results:**
- [x] "Stack Toolchain" section header sits directly above `ProjectToolsList` with matching header styling.
- [x] Tool items render crisp, uniform 20x20 icons with proper fallback for unmapped tools.
- [x] Explicit human-readable status labels clearly distinguish installed, downloadable, and unavailable tools.
- [x] Informative tooltips provide context and action guidance on hover.
- [x] Double-clicking uninstalled tools navigates to the Tools page.

**Pass Criteria:**
- Section header, icons, status labels, and tooltips render cleanly with zero clipping or layout defects.
- Tool list interaction, selection, and activation workflows remain reliable.

**If test fails:**
- Verify `ToolchainHeaderLabel` node and properties in `main.tscn`.
- Check `ProjectsController.TOOL_ICON_PATHS` and `_get_tool_icon()` caching.
- Verify `ProjectsController._populate_tools_list()` status classification logic and tooltip generation.

---

### Editor Test 3.10: Projects Page - Force Offline Toggle and ogs_tools/ Lifecycle Management

**Objective:** Verify that toggling **Force offline** ON provisions `<project_dir>/ogs_tools/` with installed tools from the Central Library, and toggling **Force offline** OFF removes `<project_dir>/ogs_tools/` while strictly preserving developer files in `<project_dir>/tools/`.

**Steps:**
1. Launch the launcher and navigate to the Projects page.
2. Select a project that has tools installed in the Central Library (e.g. `samples/sample_project` or a newly created project with Godot installed).
3. Open a file manager or terminal at the project directory root.
4. Create a developer-authored script directory and file: `<project_dir>/tools/my_script.py` (with sample content such as `print("custom automation")`).
5. In the launcher, switch to Tab 1 ("Project Details") and click the "Policy" subtab.
6. Verify the current offline policy toggles:
   - "Force offline" toggle starts unchecked.
   - Confirm `<project_dir>/ogs_tools/` does NOT exist on disk.
   - Confirm `<project_dir>/tools/my_script.py` exists on disk.
7. Click the **Force offline** toggle to turn it ON:
   - Verify the toggle activates and the status pill badge updates to "Offline Mode: Forced".
   - In your file manager, verify that `<project_dir>/ogs_tools/` has been created and populated with folders for the project tools (e.g. `ogs_tools/godot_4.7.2/`).
   - Verify that `<project_dir>/tools/my_script.py` remains completely intact and unmodified.
   - Switch to the "Toolchain" subtab and verify tool status badges indicate `✓ Installed` with tooltips indicating local `ogs_tools/` status.
8. Switch back to the "Policy" subtab and click the **Force offline** toggle to turn it OFF:
   - Verify the toggle deactivates and the status pill badge restores to "Offline Mode: Disabled".
   - In your file manager, verify that the managed `<project_dir>/ogs_tools/` directory has been cleanly removed from disk.
   - Verify that the developer-authored `<project_dir>/tools/my_script.py` file remains completely intact and untouched.
   - Switch to the "Toolchain" subtab and confirm tools now reflect Central Library linked mode status.

**Expected Results:**
- [x] Toggling "Force offline" ON automatically copies installed tools into `<project_dir>/ogs_tools/<id>_<version>/`.
- [x] Toggling "Force offline" OFF automatically deletes `<project_dir>/ogs_tools/` and restores Central Library linked mode.
- [x] Developer files in `<project_dir>/tools/` (such as `tools/my_script.py`) are never modified or deleted during `ogs_tools/` lifecycle transitions.
- [x] Toolchain status indicators and tooltips update dynamically to reflect local vs Central Library installation.

**Pass Criteria:**
- `ogs_tools/` directory is created and cleaned up accurately in response to the Force offline toggle.
- Non-OGS developer directories (including `tools/`) remain strictly isolated and preserved.

**If test fails:**
- Verify `ProjectsController.update_current_project_offline_settings()` logic.
- Verify `ProjectSealToolCopier.copy_tools_to_project()` copy logic.
- Verify `ProjectsController._remove_dir_recursive()` path containment checks.

---

### Editor Test 4: Settings Page — Mirror Configuration

**Objective:** Verify mirror root can be configured and status indicator updates correctly.

**Steps:**
1. Click "Settings" button in sidebar to navigate to Settings page
2. In the "Mirror & Offline Repository" card, observe the "Mirror Root:" field
3. Note current status in "Mirror status:" label (should say "Remote repository configured" unless the remote URL was cleared)
4. Click "Reset to Default" button
5. Observe status changes; field should clear or show default path

**Expected Results:**
- ✅ Settings page loads without errors
- ✅ "Mirror Root:" field is visible and editable
- ✅ "Reset to Default" button sets field to default/empty
- ✅ "Mirror status:" label updates to:
  - **"Mirror status: Remote repository configured"** if the default remote URL is present
  - **"Mirror status: Using default location"** if the remote URL is cleared
- ✅ Changes persist if you close and reopen the launcher (check settings later)

**Pass Criteria:**
- Settings page UI is functional
- Mirror configuration controls respond to user input
- Status indicator reflects current mirror state

**If test fails:**
- Verify PageSettings scene exists with MirrorRootContainer nodes
- Check mirror_root_path TextEdit node is properly wired in main.gd
- Confirm _load_mirror_settings() loads defaults correctly

---

### Editor Test 5: Settings Page — Remote Repository URL Configuration

**Objective:** Verify remote repository URL can be set and status shows configuration state.

**Steps:**
1. Stay on Settings page
2. In "Remote Repo URL:" field, paste (or type a test URL):
   ```
   https://raw.githubusercontent.com/OpenGameStack-Launcher/ogs-frozen-stacks/main/repository.json
   ```
3. Observe the "Mirror status:" label

**Expected Results:**
- ✅ "Remote Repo URL:" field accepts text input
- ✅ "Mirror status:" label updates to show: **"Mirror status: Remote repository configured"** (blue or distinct color)
- ✅ URL persists after closing/reopening launcher
- ✅ Clicking **"Reset to Default"** restores the default repository URL

**Pass Criteria:**
- Remote repository field is wired and functional
- Status indicator correctly recognizes remote URL configuration

**If test fails:**
- Verify mirror_repo_path TextEdit exists and is wired in main.gd
- Check _load_mirror_settings() loads repository URL from disk
- Confirm _update_mirror_status() checks for remote URL presence

---

### Editor Test 6: Seal Button State Transitions

**Objective:** Verify that "Seal for Delivery" button correctly transitions between enabled/disabled based on environment readiness.

**Steps:**
1. Load sample_project (development) — should show seal button disabled
2. Observe seal button and its tooltip
3. Load sample_project_sealed — should still show seal button disabled (tools missing from library)
4. Switch back to sample_project
5. Verify seal button is still disabled (no library tools present)

**Expected Results:**
- ✅ Seal button is **disabled** when environment is incomplete (tools missing from library)
- ✅ Seal button tooltip says: **"Download required tools from Tools page first."**
- ✅ Loading different projects updates button state dynamically
- ✅ Seal button would become **enabled** (green) if all tools were somehow present in library (not testable without actual library)

**Pass Criteria:**
- Seal button state properly reflects environment readiness
- Tooltip provides clear guidance to user
- State synchronizes across project switches

**If test fails:**
- Check ProjectsController._update_seal_button_state() logic
- Verify btn_seal_for_delivery.disabled is properly set
- Confirm environment_ready/incomplete signals are emitted correctly

---

### Editor Test 7: Per-Tool Download Workflow — Real Tool Installation

**Objective:** Perform a real tool download by using the Tools page and verify the process completes successfully.

**Prerequisites (IMPORTANT — Check Before Starting):**
1. Verify tool archives are available via **EITHER**:
   - **Local Mirror:** Tool ZIP files exist in `%LOCALAPPDATA%\OGS\Mirror\` with correct structure:
     ```
     %LOCALAPPDATA%\OGS\Mirror\
     ├── godot/4.7.2/godot_4.7.2.zip
     └── blender/4.5.7/blender_4.5.7.zip
     ```
   - **Remote Repository:** Remote URL is configured in Settings and points to a valid `repository.json` with downloadable tool links
   - **Check Settings page:** Mirror status should show "Local mirror ready" OR "Remote repository configured"
2. If neither is available, SKIP to Test 9 (offline enforcement); Test 7 requires actual tool archives

**Steps:**
1. Navigate to **Tools** page (click "Tools" button in sidebar)
2. Click **"Download"** tab to view available tools
3. Observe connectivity status indicator (should show "Online ✓" if network available)
4. Locate "godot v4.7.2" in the tools list (under "Engine" category)
5. Click the **"Download"** button next to godot v4.7.2
6. Watch progress bar as tool downloads/installs to `%LOCALAPPDATA%\OGS\Library\`. Observe dialog and progress behavior:
   - Download dialog opens with 16px horizontal and 12px vertical padding, 12px separation, and custom-styled `#1A1D24` progress bar with `#3B82F6` blue fill and rounded corners.
   - Status label directly above the bar acts as the single authoritative progress readout without duplicate percentage text inside the bar.
   - For standard downloads with known size, progress bar shows percentage and label formats as `X.X / Y.Y MB`.
   - For remote downloads without Content-Length (such as HTTP redirects or chunked streams), progress bar remains in indeterminate mode displaying `X.X MB downloaded` without prematurely jumping to "Installing...".
7. Wait for completion (may take 30+ seconds depending on archive size)
8. Observe final status when complete
9. Switch to **"Installed"** tab and verify godot v4.7.2 now appears there
10. Return to **Projects** page and reload sample_project
11. Verify godot v4.7.2 no longer shows ⚠️ warning indicator

**Expected Results:**
- ✅ Tools page loads without errors
- ✅ Download tab shows available tools with "Download" buttons
- ✅ Connectivity status shows "Online ✓" (if network available)
- ✅ Clicking "Download" button starts the download
- ✅ Download dialog opens with 16px horizontal and 12px vertical padding, `#3B82F6` styled progress bar, and single authoritative status text without duplicate percentage readouts
- ✅ Progress bar appears showing download percentage (or indeterminate mode with `X.X MB downloaded` when Content-Length is unavailable)
- ✅ Auto-transition to "Installing..." occurs only after the download payload is completely received
- ✅ All other download buttons become disabled during active download
- ✅ "Cancel" button appears (optional: click it and verify download stops)
- ✅ Download progresses without crashes (status updates during process)
- ✅ Tool is extracted to `%LOCALAPPDATA%\OGS\Library\godot\4.7.2\` correctly
- ✅ Download completes and button changes to show "Installed" or disappears from Download tab
- ✅ Installed tab now lists godot v4.7.2
- ✅ Projects page updates to reflect tool availability (indicator removed)

**Pass Criteria:**
- Download workflow executes without crashes
- Tool is properly downloaded/installed to library
- Progress is visible during operation
- Projects page automatically syncs with library state

**If test fails:**
- Check that tool archives exist in expected location
- Verify Settings shows "Local mirror ready" or "Remote repository configured"
- Check console for extraction/download errors
- Verify write permissions to `%LOCALAPPDATA%\OGS\Library\`
- If using remote, confirm network is accessible
- Check download status label output for specific error messages
- Verify ToolsController is wired to trigger Projects page refresh

---

### Editor Test 8: Seal Button Enabled & Real Seal Operation

**Objective:** Verify seal button enables after successful tool downloads and perform a real seal operation.

**Prerequisites:**
- Editor Test 7 completed successfully (godot v4.7.2 now present in library)
- sample_project still loaded from Test 7

**Steps:**
1. On Projects page, verify the "Seal for Delivery" button is now **enabled** (green, no longer grayed out)
2. Verify seal button tooltip is cleared (should not say "Download required tools...")
3. Click "Seal for Delivery" button
4. Observe confirmation view in seal dialog:
   - Verify confirmation view displays target project name, configured stack tools, and advisory notice explaining standalone packaging
   - Verify "Confirm" (PrimaryButton) and "Cancel" (SecondaryButton) buttons are visible
5. Click "Confirm" to start packaging:
   - Verify secondary "Cancel" button hides and the main action button displays "Cancel" and remains enabled
   - Verify two-phase determinate progress reporting:
     - Step 1/2 (Copying tools): `SealProgressBar` displays determinate progress (0% to 100%), while `StatusLabel` and `OutputLabel` display "Step 1/2: Copying tools (X of Y files)" with thousands comma separators where applicable
     - Step 2/2 (Creating ZIP archive): `SealProgressBar` resets to 0% and advances to 100%, while `StatusLabel` and `OutputLabel` display "Step 2/2: Creating ZIP archive (X of Y files)" with thousands comma separators
     - Elapsed timer displays on `OutputLabel` ("Elapsed time: Xs") alongside progress status
6. When complete:
   - Verify `SealProgressBar` hides
   - Verify dialog "Close" button is re-enabled
   - Verify `StatusLabel` modulates to success green (`#22C55E`, "✓ Project sealed successfully!")
   - Verify OutputLabel formats archive filename, size in MB, and copied tools with canonical display names via `ToolCategoryMapper` (e.g. "• Godot v4.7.2")
7. Note the sealed archive location and filename
8. (Optional) Click "Open Sealed Folder" to verify archive was created. Inspect or extract the archive contents to verify that embedded tools reside in `<project_root>/ogs_tools/` rather than `<project_root>/tools/`.
9. Close seal dialog

**Expected Results:**
- ✅ Seal button transitions from disabled -> enabled (green color)
- ✅ Seal button tooltip is empty or cleared
- ✅ Clicking seal button opens pre-seal confirmation view with project name, tools list, and advisory notice
- ✅ Clicking "Confirm" transitions dialog in-place to active packaging
- ✅ Seal dialog displays two-phase determinate progress:
  - Step 1/2: "Step 1/2: Copying tools (X of Y files)" with determinate progress bar from 0% to 100%
  - Step 2/2: "Step 2/2: Creating ZIP archive (X of Y files)" with progress bar resetting to 0% and advancing to 100%
  - Thousands comma formatting applied to file counts (e.g. "1,234 of 5,678 files")
  - Modal action button displays enabled "Cancel" during active packaging, allowing user interruption
- ✅ Seal process completes without crashes
- ✅ Final status displays:
  - `SealProgressBar` is hidden
  - Modal "Close" button is re-enabled
  - `StatusLabel` updates to vibrant success green (`#22C55E`)
  - Output area lists copied tools using canonical display names (e.g., "• Godot v4.7.2")
- ✅ Sealed .zip archive is created with substantial size (>5 MB, confirming tools embedded)
- ✅ Archive filename includes timestamp or project name (e.g., `sample_project_sealed_20260221.zip`)
- ✅ Dialog closes cleanly when "Close" is clicked

**Pass Criteria:**
- Seal button correctly transitions to enabled state
- Seal dialog renders and responds without errors
- Seal operation completes successfully
- Archive is created and accessible

**If test fails:**
- Verify `%LOCALAPPDATA%\OGS\Library\godot\4.7.2\` and `%LOCALAPPDATA%\OGS\Library\blender\4.5.7\` contain files
- Check console for seal operation errors
- Confirm write permissions to output directory (typically user's home)
- Verify SealController.seal_for_delivery() logic
- Check seal_dialog scene structure in main.tscn

---

### Editor Test 8.1: Active Seal Cancellation and Disk State Rollback

**Objective:** Verify that clicking "Cancel" during active sealing immediately disables the button, updates status text, cooperatively aborts the packaging worker, restores the project filesystem to its pre-seal state, and cleanly dismisses via "Close".

**Prerequisites:**
- Sample project (or a test project) with tools present in the Central Library so "Seal for Delivery" is enabled
- Pre-existing custom file in the project (e.g. `<project_path>/ogs_tools/custom_tool/keep.txt`), developer automation script (e.g. `<project_path>/tools/build_helper.py`), and custom `ogs_config.json` text to verify preservation

**Steps:**
1. In the target project directory, create a pre-existing directory `<project_path>/ogs_tools/custom_tool` containing a text file `keep.txt` with sample text. In addition, create a developer-authored automation script `<project_path>/tools/build_helper.py`.
2. In `<project_path>/ogs_config.json`, add a custom property (e.g. `{"custom_flag": true, "offline_mode": false}`).
3. In the launcher, click **"Seal for Delivery"**.
4. In the confirmation dialog, verify the target project name and configured tools appear, then click **"Confirm"**.
5. While sealing is actively progressing (during Step 1/2 tool copying or Step 2/2 archive compression):
   - Observe that the bottom action button is labeled **"Cancel"** and is enabled.
   - Click **"Cancel"**.
6. Observe immediate UI state:
   - Verify the "Cancel" button immediately disables to prevent double-clicks.
   - Verify the status label updates to: **"Cancelling and restoring project state..."**.
7. Wait for worker thread cancellation and rollback completion (typically 1-2 seconds):
   - Verify the status label updates to: **"Seal cancelled."**.
   - Verify the output label displays: **"Packaging was cancelled by user.\nProject state has been restored."**.
   - Verify `SealProgressBar` hides.
   - Verify the action button text changes to **"Close"** and becomes enabled.
8. Inspect the filesystem on disk:
   - Verify any newly copied tool directories under `<project_path>/ogs_tools/` have been removed.
   - Verify the pre-existing `<project_path>/ogs_tools/custom_tool/keep.txt` is intact and undamaged.
   - Verify the developer-authored `<project_path>/tools/build_helper.py` script and `tools/` folder are intact and untouched.
   - Verify `<project_path>/ogs_config.json` was restored to its exact pre-seal contents (`{"custom_flag": true, ...}`).
   - Verify no incomplete `.zip` archive exists in the parent directory.
9. Click **"Close"** in `SealDialog` and verify the dialog dismisses cleanly.

**Expected Results:**
- [x] Action button displays "Cancel" and remains clickable during active sealing.
- [x] Clicking "Cancel" immediately disables the button and updates status to "Cancelling and restoring project state...".
- [x] Worker thread aborts without hanging or crashing.
- [x] Disk state rollback removes transient tool copies and partial zip archives.
- [x] Pre-existing tools, custom notes, and original `ogs_config.json` are preserved.
- [x] Dialog transitions to "Seal cancelled." with enabled "Close" button.
- [x] Clicking "Close" dismisses the dialog cleanly.

**Pass Criteria:**
- User can interrupt in-flight sealing at any time.
- Rollback leaves project in exact pre-seal state.
- No file locks, orphaned threads, or process crashes occur.

**If test fails:**
- Check console for `seal_cancel_requested` and `seal_rollback_completed` log events.
- Verify `ProjectSealer._rollback()` logic.
- Confirm open `FileAccess` and `ZIPPacker` handles are closed before file deletion.

---

### Editor Test 9: Offline Mode Enforcement — Launch Tool with Offline Active

**Objective:** Verify that launching a tool when offline is prevented with clear error messaging.

**Steps:**
1. Load sample_project_sealed (which has force_offline=true)
2. Tools list shows "godot v4.7.2" and "blender v4.5.7"
3. Select "godot v4.7.2" from tools list
4. Try to click "Launch" button (or observe if it's disabled)
5. If button is enabled, click it; if disabled, note the state

**Expected Results:**
- ✅ "Launch" button is either:
  - **Disabled** when offline mode is active (preferred UX), OR
  - **Enabled** but clicking shows error dialog: "Launching tools offline is not permitted — tools not found in local library."
- ✅ No external network calls are attempted
- ✅ Output console shows no socket-related errors

**Pass Criteria:**
- Tool launch is prevented in offline mode by design
- User receives clear feedback (disabled button or error message)

**If test fails:**
- Check OfflineEnforcer.is_offline() is called before launch
- Verify ToolLauncher throws appropriate error when offline
- Confirm error dialog or button disabling is implemented

---

### Editor Test 10: Code Category and Tooling Verification (Git and VSCodium)

**Objective:** Verify that "Code Tools" section renders under both Installed and Download tabs with official icons, adding code tools skips asset folder creation, and launch behaviors operate with portable settings injection and offline telemetry suppression.

**Steps:**
1. Navigate to the **Tools** page and inspect both the **Installed** and **Download** tabs.
2. Confirm that a dedicated "Code Tools" section appears beneath "Audio Tools" with headers and container layout matching other categories.
3. Verify that Git and VSCodium display their official transparent icons (`Images/tools/Git.png` and `Images/tools/VSCodium.png`) and clean display names ("Git" and "VSCodium").
4. Return to the **Projects** page and select a project (or create a new test project).
5. Click **"Add Tool"** and select **"git"**; then repeat and add **"vscodium"**.
6. Inspect the project directory structure on disk: confirm that no `assets/Code/` or `assets/Code/git` / `assets/Code/vscodium` folders were created.
7. Select **"git"** in the project tools list and click **"Launch"**:
   - Verify Git Bash opens with the project root directory as its working directory (`--cd=<project_dir>`).
8. Select **"vscodium"** in the project tools list and click **"Launch"**:
   - Verify VSCodium opens with the project root as the workspace folder.
   - Inspect `<project_dir>/.vscode/settings.json` and confirm that `"git.path"` points to `<git_tool_dir>/cmd/git.exe` and `"git.enabled": true`, while preserving any existing settings.
9. Load an offline project (with `force_offline=true` in `ogs_config.json`) and launch VSCodium:
   - Check the console logs to confirm `--disable-telemetry` was passed in the launch arguments.

**Expected Results:**
- ✅ "Code Tools" section renders under both Installed and Download tabs with proper visual hierarchy.
- ✅ Official Git and VSCodium icons render crisply with clean display names.
- ✅ Adding Git or VSCodium skips creating empty `assets/Code/*` folders.
- ✅ Git Bash launches directly into the project directory root.
- ✅ VSCodium launches workspace at project root and auto-configures portable Git in `.vscode/settings.json`.
- ✅ VSCodium receives `--disable-telemetry` when offline mode is active.

**Pass Criteria:**
- Code category tools integrate cleanly across Tools and Projects pages.
- Git and VSCodium launch with proper arguments and automatic configuration.
- Air-gap telemetry suppression is enforced.

---

### Editor Test 11: Project Tools List Selection and Launch Verification

**Objective:** Verify that selecting or double-clicking any tool in the Project Tools List sets it as the active launch tool at the project root, clears any selection in the Project Explorer tree, and properly resets launch state across project switches.

**Steps:**
1. Select a project with installed tools (such as `sample_project` or any project containing Godot, VSCodium, or Git).
2. Click on a file or folder in the Project Explorer tree to select it (verify it highlights).
3. In the **Project Tools** list on the right, click on a tool (e.g. VSCodium or Git):
   - Verify the tool is highlighted in the tools list.
   - Verify that the selection in the Project Explorer tree is immediately cleared.
   - Verify the launch button updates to display contextual text (e.g. `Launch VSCodium v1.143.17232` or `Launch Godot v4.7.2`) and becomes enabled.
4. Click the launch button (e.g. **"Launch <Tool>"**):
   - Verify the selected tool launches at the project root directory.
   - Verify that no "No tool selected or no known tool associated with this file/folder" warning is shown.
5. In the **Project Tools** list, double-click an installed tool:
   - Verify that double-clicking directly triggers tool launch at the project root directory.
6. Click on a file or folder in the Project Explorer tree again:
   - Verify that the selected tool in the Project Tools list is immediately deselected.
7. Switch to another project in the Projects list:
   - Verify that previous launch tool selections and paths are reset completely.

**Expected Results:**
- Clicking a tool in the Project Tools list designates it as the active launch target and clears Project Explorer tree selections.
- Clicking "Launch Selected Tool" or double-clicking launches the selected tool at the project root directory.
- Selecting items in Project Explorer deselects the Project Tools list.
- Switching projects clears previous launch state without leaking across projects.

**Pass Criteria:**
- Project Tools list and Project Explorer maintain mutual deselection.
- Single-click launch and double-click activation both succeed at project root.
- Launch state is cleared upon project switching or launch button disablement.

---

### Editor Test 12: Stack-Aware Project Explorer VSCodium Mappings and Double-Click Launch

**Objective:** Verify that Project Explorer is stack-aware: displaying developer script, shader, text, and structured data files with the VSCodium icon when VSCodium is pinned, pruning text/script files in Godot-only stacks, suppressing internal engine and launcher metadata files, launching files immediately on double-click, and creating default text files when VSCodium is present.

**Steps:**
1. Select or create a project with VSCodium pinned in its stack (e.g. Godot + VSCodium).
2. Inspect the Project Explorer tree view on the right:
   - Confirm non-excluded text, script, shader, and data files (`.gd`, `.cs`, `.gdshader`, `.shader`, `.txt`, `.md`, `.csv`, `.json`, `.yaml`, `.yml`, `.toml`) appear in the tree.
   - Confirm each recognized file displays the official VSCodium icon (`Images/tools/VSCodium.png`) at a max width of 20px.
   - Confirm internal launcher and engine metadata files (`ogs_stack.json`, `ogs_config.json`, `ogs_metadata.json`, `.import`, `.uid`, `.cfg`, `.tres`, `.tscn`) remain strictly hidden.
3. Double-click any recognized text or script file (e.g. `main.gd` or `notes.txt`) in the Project Explorer:
   - Confirm the file is activated and VSCodium launches targeting that file.
4. Switch to a Godot-only project (a project without VSCodium in its stack):
   - Confirm that `.gd`, `.txt`, `.md`, and `.json` files are pruned from the tree.
   - Confirm only `project.godot` and binary asset tool files/folders appear in the tree.
5. In a project with VSCodium, click "New File" and enter a name with no extension (e.g. `todo_notes`):
   - Confirm `.txt` is automatically appended to the filename.
   - Confirm an empty file is created on disk at the target folder.
   - Confirm VSCodium launches targeting the newly created file.

**Expected Results:**
- [x] Text, script, shader, and data files display with the VSCodium icon when VSCodium is in the stack.
- [x] Internal launcher and engine metadata files remain hidden even when `.json` is supported.
- [x] Godot-only projects prune text and script files to prevent unsupported tool associations.
- [x] Double-clicking any launchable file in Project Explorer immediately triggers tool launch targeting that file.
- [x] Creating a new file without an extension in a VSCodium stack defaults to `.txt` and launches VSCodium.

**Pass Criteria:**
- Project Explorer accurately reflects stack capabilities.
- Double-click file activation triggers tool launch.
- Metadata files are never surfaced.
- Text file creation defaults to `.txt` with VSCodium.

**If test fails:**
- Check `scripts/tools/file_type_mapper.gd` for `VSCODIUM_EXTENSIONS`, `EXCLUDED_FILENAMES`, and `EXCLUDED_EXTENSIONS`.
- Verify `scripts/projects/project_explorer.gd` signal `file_activated` emission in `_on_item_activated()`.
- Check `scripts/projects/projects_controller.gd` connection `_on_explorer_file_activated()` and `_on_new_file_confirmed()`.

---

### Editor Test 13: Debug MCP Visual QA Bridge Verification

**Objective:** Verify that `McpInteractionServer` runs during debug execution, binds to `127.0.0.1:9090`, allows scene tree and UI element inspection, captures viewport screenshots via `mcp_client.py`, and cleans up properly.

**Steps:**
1. Start OGS Launcher in debug mode (press F5 in Godot or run `godot` in terminal).
2. Open PowerShell and run:
   ```powershell
   python mcp_client.py ping
   ```
3. Capture a viewport screenshot:
   ```powershell
   python mcp_client.py screenshot
   ```
4. Query UI elements:
   ```powershell
   python mcp_client.py get_ui_elements
   ```
5. Terminate the debug launcher and clean up screenshots:
   ```powershell
   Stop-Process -Name "Godot*" -Force -ErrorAction SilentlyContinue
   Get-ChildItem -Path screenshot*, agent_screenshot* -ErrorAction SilentlyContinue | Remove-Item -Force
   ```

**Expected Results:**
- ✅ `python mcp_client.py ping` returns JSON with `status: ok` and OS details.
- ✅ `python mcp_client.py screenshot` generates `screenshot.png` matching launcher window dimensions (1024x700).
- ✅ `python mcp_client.py get_ui_elements` returns JSON list of all active Control nodes with positions and sizes.
- ✅ Background process terminates cleanly and releases port `9090`.

**Pass Criteria:**
- Bridge responds reliably on localhost port 9090 in debug mode.
- Screenshot captures rendered viewport.
- Cleanup releases file locks and network port.

**If test fails:**
- Confirm `project.godot` registers `McpInteractionServer` under `[autoload]`.
- Check if port 9090 is in use (`Get-NetTCPConnection -LocalPort 9090`).
- Ensure launcher is running in debug mode (`OS.is_debug_build() == true`).

---

### Editor Test 14: Primary Projects Folder Configuration and Auto-Generated ogs_config.json

**Objective:** Verify that the Primary Projects Folder setting in PageSettings allows configuring and resetting the project directory, affects New Project creation, and verify that importing a project containing only `ogs_stack.json` auto-generates a valid `ogs_config.json`.

**Steps:**
1. Navigate to the **Settings** page (click "Settings" in sidebar).
2. Locate the **Projects** section at the top of the Settings page.
3. Verify that the **Primary Projects Folder** input displays the default path hint pointing to `%USERPROFILE%\OGS_Projects` (or `$HOME/OGS_Projects`).
4. Click **"Browse"** next to Primary Projects Folder:
   - Select a custom folder (such as a temporary folder `user://custom_projects` or `C:\Temp\Custom_OGS_Projects`).
   - Confirm the input field updates to the selected folder path.
5. Navigate to the **Projects** page and click **"New Project"**:
   - Inspect the instructions label inside the New Project dialog.
   - Confirm the instructions label states that the folder will be created under the custom folder path.
   - Enter `Manual_Test_Project` and click **OK**.
   - Verify that the new project directory `Manual_Test_Project` is created inside the custom folder on disk.
6. Return to the **Settings** page and click **"Reset to Default"** next to Primary Projects Folder:
   - Verify the input field clears and placeholder text returns to the default user directory.
   - Return to Projects page, click "New Project", and confirm the instructions label points back to the default OGS Projects directory.
7. Prepare a test folder containing ONLY `ogs_stack.json` (no `ogs_config.json`):
   - In a temporary folder, create `ogs_stack.json` with a valid stack payload (`{"schema_version": 1, "stack_name": "Stack Only Test", "tools": []}`).
   - Ensure no `ogs_config.json` exists in that directory.
8. On the Projects page, click **"Add Local Project"**:
   - In the folder picker, select the temporary folder.
   - Confirm the "Add Project" button in the picker is enabled.
   - Click "Add Project" in the picker dialog.
   - Verify the project is added to the Project Library and selected.
   - Inspect the folder on disk: verify `ogs_config.json` has been auto-generated with default offline settings (`offline_mode: false`, `force_offline: false`).

**Expected Results:**
- [x] Primary Projects Folder controls render cleanly at the top of the Settings page.
- [x] Browse button opens directory dialog and updates path.
- [x] New Project dialog instructions label reflects active primary folder.
- [x] Project scaffolding is created in the configured folder.
- [x] Reset to Default reverts the primary folder to the standard default path.
- [x] Projects with only `ogs_stack.json` are accepted by Add Local Project.
- [x] Missing `ogs_config.json` is auto-generated on disk with valid default settings.

**Pass Criteria:**
- Custom projects folder persists and redirects project creation.
- Reset to Default restores standard directory.
- Projects containing only ogs_stack.json import successfully with auto-generated configuration.

---

### Editor Test 15: Remote Project Git Cloner Backend and URL Security Validation

**Objective:** Verify that `RemoteProjectCloner` accurately resolves PortableGit from the Central Library, validates and sanitizes remote Git URLs according to strict air-gap and injection-hardening rules, extracts clean slugs, suggests collision-free folder names, and enforces two-phase manifest verification.

**Steps:**
1. Verify PortableGit discovery in Central Library:
   - Run a test script or evaluate in headless runner: `RemoteProjectCloner.is_git_installed()`.
   - Confirm it returns `true` when Git is extracted at `%LOCALAPPDATA%\OGS\Library\git\<version>\cmd\git.exe` (Windows) or `bin/git` (Unix/macOS).
   - Confirm `RemoteProjectCloner.resolve_git_executable()` returns the absolute path to the binary with the highest installed semantic version.
2. Verify remote repository URL security validation:
   - Test valid URLs: `https://github.com/org/repo.git`, `http://localhost:3000/repo.git` (local LAN mirror), `ssh://git@github.com/org/repo.git`, and `git@github.com:org/repo.git`.
   - Confirm all valid URLs return `valid: true`.
   - Test disallowed URLs:
     - Argument injection: `-u https://...` or `--upload-pack=calc.exe` (fails with `argument_injection`).
     - Disallowed protocols: `file:///C:/path` and `ext::sh -c evil` (fails with `disallowed_protocol`).
     - Local paths: `C:\Projects\repo`, `/var/repos/repo`, `./repo`, `../repo` (fails with `local_path`).
     - Shell metacharacters: `https://github.com/org/repo;rm -rf /`, `https://... & echo hacked` (fails with `shell_metacharacters`).
     - Illegal characters and control codes (fails with `illegal_characters`).
3. Verify slug extraction and folder collision naming:
   - Extract slug from `https://github.com/org/my-game-repo.git/` -> `my-game-repo`.
   - Call `suggest_next_available_folder_name(dest_root, "my-game-repo")` when `my-game-repo` already exists: verify it suggests `my-game-repo-1`, then `my-game-repo-2`.
4. Verify air-gap enforcement:
   - Enable offline mode (`OfflineEnforcer.set_offline(true)`).
   - Call `cloner.clone_project_async("https://github.com/org/repo.git", "repo", dest_root)`.
   - Verify `clone_failed` signal emits with error code `offline` without spawning child processes.
5. Verify two-phase manifest verification:
   - When cloning a repository lacking `ogs_stack.json` at root: verify `clone_failed` emits `missing_ogs_stack_json` and the target directory is deleted safely within destination bounds.

**Expected Results:**
- [x] PortableGit executable resolves accurately to the highest installed semantic version.
- [x] Allowed URL schemes (https, http, ssh, scp) pass validation.
- [x] Injection attacks, disallowed protocols (file, ext), local paths, and shell metacharacters are rejected.
- [x] Slugs and collision avoidance names generate deterministically.
- [x] Offline mode immediately blocks clone requests without spawning network processes.
- [x] Two-phase manifest check deletes incomplete directories when ogs_stack.json is missing or invalid.

**Pass Criteria:**
- RemoteProjectCloner passes all validation and lifecycle checks.
- Git arguments include hardened configuration flags.
- Cleanup never deletes outside destination root.

---

### Editor Test 16: Add Remote Project Button and Modal Cloning Workflow

**Objective:** Verify that the 3-button Projects toolbar renders with equal width and 16px separation, missing PortableGit triggers a guided navigation prompt to the Tools page, the modal dialog handles URL entry and destination overrides, folder collisions offer auto-incremented naming suggestions, active clones can be cancelled cleanly, and offline mode disables the button with a descriptive tooltip.

**Steps:**
1. Inspect the Projects page top toolbar:
   - Verify three buttons are displayed in order: "Add Local Project", "Add Remote Project", and "New Project".
   - Confirm all three buttons have equal horizontal expansion (`size_flags_horizontal = 3`) and are separated by 16px horizontal spacing.
2. Missing-Git guided prompt verification:
   - Temporarily rename or move any extracted Git folder in the Central Library (`%LOCALAPPDATA%\OGS\Library\git`).
   - Click **"Add Remote Project"**.
   - Confirm an exclusive modal dialog titled "Git Required" appears stating that PortableGit must be installed.
   - Click **"Go to Tools"** and verify the launcher automatically switches to the Tools page with the Download tab focused.
   - Restore the Git folder in the Central Library.
3. Clone dialog, sizing, and URL validation:
   - Click **"Add Remote Project"**.
   - Verify an exclusive modal dialog titled "Add Remote Project" opens with focus on the repository URL input field.
   - Verify the dialog renders with compact, bounded dimensions (approx. 540x280 to 540x320px) with 10px MarginContainer padding on all sides, the header text wraps smoothly across lines without vertical ballooning, and both Clone and Cancel buttons remain visible within view.
   - Confirm the Destination Folder field is pre-filled with the active Primary Projects Folder.
   - Confirm the "Clone" button is initially disabled.
   - Type whitespace into the URL field: confirm "Clone" remains disabled.
   - Enter a valid repository URL (e.g. `https://github.com/OpenGameStack/sample-project.git`): confirm "Clone" becomes enabled.
   - Click **"Browse..."** next to Destination Folder: select an alternate directory in the folder picker and confirm the destination updates.
4. Folder collision resolution and sizing:
   - In your destination folder, create a test directory named `sample-project`.
   - Enter `https://github.com/OpenGameStack/sample-project.git` in the URL field and click **"Clone"**.
   - Confirm an exclusive modal dialog titled "Folder Name Collision" appears.
   - Verify the collision dialog renders with bounded dimensions (approx. 480x160 to 480x260px) with 10px MarginContainer padding on all sides, the warning text and any collision error labels wrap cleanly across lines without stretching the window horizontally, and Continue and Cancel buttons remain visible and centered.
   - Confirm the suggested folder name is auto-incremented to `sample-project-1`.
   - Click **"Cancel"** on the collision dialog and remove the temporary test directory.
5. In-progress cancellation:
   - Enter a valid URL for a repository and click **"Clone"**.
   - While the status label displays cloning activity, click **"Cancel"**.
   - Confirm the Cancel button text immediately changes to "Cancelling..." and disables.
   - Confirm the clone process is terminated and the dialog resets to its idle input state.
6. Offline mode enforcement:
   - Select a project in Project Library and switch to the Project Details tab.
   - Under Project Offline Policy, toggle "Offline mode" to enabled.
   - Return to the Project Library tab (or observe top toolbar): verify **"Add Remote Project"** is disabled.
   - Hover over the button: verify the tooltip reads: `"Disabled because OGS Launcher is currently in offline mode."`
   - Return to Project Details and disable offline mode: verify the button re-enables and the tooltip clears.

**Expected Results:**
- [x] Three-button toolbar layout renders with equal button widths and 16px separation.
- [x] Missing PortableGit opens guided dialog and "Go to Tools" navigates to Tools page.
- [x] Modal clone dialog renders at compact, bounded dimensions (~540x280 to 540x320px) with 10px MarginContainer padding and word-wrapped header/status labels without vertical ballooning.
- [x] Modal dialog pre-fills primary folder and enables Clone button only when non-empty URL is provided.
- [x] Folder collision dialog renders at compact, bounded dimensions (~480x160 to 480x260px) with 10px MarginContainer padding and word-wrapped warning/error text without horizontal stretching.
- [x] Folder collision dialog suggests auto-incremented folder names (slug-1, slug-2).
- [x] Cancellation terminates child processes and resets the dialog cleanly.
- [x] Offline mode disables Add Remote Project with descriptive tooltip.

**Pass Criteria:**
- User-facing remote project clone workflow functions reliably.
- Modals are exclusive and unresizable.
- Offline mode and missing-Git guidance protect air-gap and user experience.

---

### Editor Test 17: Shell Content Margins and Standard Typographic Scale

**Objective:** Verify that `AppLayout/Content` enforces standard 20px horizontal and 16px vertical margins, preventing content from sitting flush against the window borders, and verify that the typographic hierarchy across page titles (24px), section headers (18px cyan accent), form labels/body (16px), and secondary/metadata labels (13px muted) renders legibly without clipping.

**Steps:**
1. Launch OGS Launcher in editor mode or standalone.
2. Projects page inspection:
   - Verify 20px left margin between the sidebar panel and page content.
   - Verify 20px right margin between project cards/scrollbars and the right window edge.
   - Verify 16px top margin above the "Projects" title.
   - Verify 16px bottom margin below the action row buttons ("Open Project", "Remove Project" in Project Library, and "Launch" / "Seal for Delivery" in Project Details) so buttons do not sit directly on the bottom window edge.
   - Verify "Projects" page title renders with prominent 24px font size.
   - Verify "Project Explorer" header renders with 18px font size and cyan accent color (`Color(0.45, 0.8, 1.0)`).
   - In Project Details, verify "Project Offline Policy" section header renders with 18px font size and cyan accent color (`Color(0.45, 0.8, 1.0)`).
   - Verify status labels ("Status: ...", "Offline Mode: ...") render with compact 13px font size and muted slate styling (`Color(0.65, 0.70, 0.78)`).
3. Tools page inspection:
   - Click **"Tools"** in the sidebar.
   - Verify "Tools" page title renders at 24px.
   - Verify "Refresh" button maintains 20px clearance from right window edge.
   - Verify category headers ("Engine", "2D Tools", "3D Tools", "Audio", "Code") preserve their distinct category colors.
   - Verify "Status: Online" or offline messages render at 13px font size.
4. Settings page inspection:
   - Click **"Settings"** in the sidebar.
   - Verify "Settings" page title renders at 24px.
   - Verify section headers ("Projects Directory", "Mirror & Offline Repository") render at 18px with cyan accent color inside dedicated section cards, with 13px muted helper descriptions beneath each header, and verify that no project-specific offline controls appear in Settings.
   - Verify form row labels ("Primary Projects Folder:", "Mirror Root:", "Remote Repo URL:") render at standard 16px body font size with a uniform minimum width of 195px ensuring aligned text inputs.
   - Verify secondary metadata labels ("Mirror status: ...") render at 13px muted color.

**Expected Results:**
- [x] Uniform 20px horizontal and 16px vertical content margins across Projects, Tools, and Settings pages.
- [x] Bottom action buttons and right scrollbars do not touch or clip against the outer window borders.
- [x] Page titles render at 24px font size.
- [x] Section headers render at 18px font size with high-contrast cyan accent styling.
- [x] Secondary status and metadata labels render at 13px font size with muted slate styling.
- [x] Custom tool category colors in Tools page remain distinct and intact.

**Pass Criteria:**
- Main layout content does not collide with window borders.
- Typographic scale clearly separates page titles, section headers, form controls, and secondary status labels across all views.

---

### Editor Test 18: Sidebar Brand Header, Active Page Highlight, and Connectivity Footer

**Objective:** Verify that the redesigned sidebar features the persistent brand header (32x32 logo and title), active page highlight styling with accent border on the active navigation button, and footer connectivity indicator and launcher version.

**Steps:**
1. Launch OGS Launcher in editor mode or standalone.
2. Brand Header Inspection:
   - Verify 32x32 OGS logo (`res://Images/logo.png`) renders crisply at the top left.
   - Verify "OGS Launcher" title renders in 16px font next to the logo.
   - Verify horizontal separator line below the brand header divides branding from navigation buttons.
3. Active Page Highlight Inspection (Startup):
   - Verify "Projects" button is highlighted as active with an elevated dark background (`Color(0.18, 0.22, 0.28)`), bright white font color, and a 3px primary blue left border (`Color(0.35, 0.68, 0.95)`).
   - Verify "Tools" and "Settings" buttons display flat normal styling with no left border and muted text color (`Color(0.70, 0.75, 0.82)`).
4. Page Navigation Switching:
   - Click "Tools" in the sidebar.
   - Verify the "Tools" button transitions to active styling with the 3px blue left border and bright font color.
   - Verify the "Projects" button restores normal flat styling with 0px left border.
   - Click "Settings" in the sidebar.
   - Verify the "Settings" button transitions to active styling and "Tools" restores normal flat styling.
5. Sidebar Footer Inspection:
   - Verify the expanding spacer pushes the footer container cleanly to the bottom of the sidebar.
   - Verify the footer separator line.
   - Verify the connectivity status label displays "● Offline" (in amber) or "● Online" (in green) depending on repository connectivity.
   - Verify the version label displays the launcher version (e.g. "v0.3.0").
6. Connectivity State Synchronization:
   - In the Project Details tab under Project Offline Policy, toggle "Force offline" (or "Offline mode") to ON.
   - Verify the sidebar footer status label immediately updates to "● Offline" in amber with descriptive tooltip ("Offline Mode (enforced: force_offline)").
   - Toggle offline mode OFF (when connected to the internet) and click "Check for Updates" or refresh on Tools page.
   - Verify the sidebar footer status label updates to "● Online" in green with tooltip ("Online: Connected to repository").

**Expected Results:**
- [x] Persistent brand header displays 32x32 logo, "OGS Launcher" title, and divider.
- [x] Active page highlight clearly identifies the active view with an elevated background and 3px blue left accent border.
- [x] Inactive navigation buttons display muted flat styling.
- [x] Navigation clicks cleanly transfer the active highlight to the selected page.
- [x] Sidebar footer displays global connectivity state and launcher version.
- [x] Toggling offline mode immediately updates the footer status indicator between green Online and amber Offline.

**Pass Criteria:**
- Sidebar branding and active highlights render cleanly without visual glitches.
- Active highlight transfers seamlessly on page switching.
- Global connectivity indicator accurately reflects OfflineEnforcer and ToolsController state.

---

### Editor Test 19: Semantic Button Variations and CheckButton Toggle Styling

**Objective:** Verify that primary calls to action, secondary neutral/utility actions, and destructive actions have distinct visual styling via Button theme type variations, and verify that CheckButton toggles render as clean rows without solid rectangular button bars.

**Steps:**
1. Launch OGS Launcher in editor mode or standalone.
2. Projects Page - Action Buttons and Visual Hierarchy:
   - Verify "New Project" renders with vibrant brand-blue background (`Color(0.20, 0.48, 0.78)`), brighter hover state (`Color(0.26, 0.56, 0.88)`), and high-contrast cyan focus ring (`PrimaryButton`).
   - Verify "Add Local Project" and "Add Remote Project" render with dark slate background (`Color(0.18, 0.21, 0.26)`) and 1px border (`SecondaryButton`).
   - Select a project in the Project Library.
   - Verify "Remove Project" renders with dark surface and muted crimson border (`Color(0.65, 0.22, 0.25)`), transitioning to crimson hover fill (`DangerButton`).
   - Verify "Open Project" renders with standard default button styling.
   - Navigate to the Project Details tab.
   - In the bottom action row (`ProjectDetailsActionRow`), verify "Launch Selected Tool" and "Seal for Delivery" display vibrant brand blue (`PrimaryButton`) side-by-side.
   - Verify "Add Tool", "Change Version", "New Folder", and "New File" buttons display dark slate with subtle borders (`SecondaryButton`).
   - Verify "Remove Tool" displays dark surface with muted crimson border and crimson hover (`DangerButton`).
3. Tools Page - Dynamic Tool Card Buttons:
   - Click "Tools" in the sidebar.
   - Switch to the "Download" tab.
   - Verify uninstalled tool "Download" buttons render with vibrant brand blue (`PrimaryButton`).
   - If an active download is running, verify the "Cancel" button displays secondary styling (`SecondaryButton`).
   - Switch to the "Installed" tab.
   - Verify installed tool "Remove" buttons display danger styling with crimson border and hover (`DangerButton`).
   - Verify the top-right "Refresh" button displays secondary styling (`SecondaryButton`).
4. Project Details and Settings Pages - CheckButton Toggles and Utility Buttons:
   - Switch to the Project Details tab in Projects.
   - Inspect "Offline mode" and "Force offline" toggle controls under Project Offline Policy.
   - Verify they render as clean, lightweight toggle switch rows with adjacent explanatory helper descriptions using empty background styleboxes (`StyleBoxEmpty`) without solid rectangular action button backgrounds.
   - Hover over the switches and verify a subtle translucent hover highlight (`Color(1.0, 1.0, 1.0, 0.04)`) with 4px rounded corners.
   - Navigate to Settings: verify directory "Browse" and "Reset to Default" buttons render as secondary buttons with slate background and subtle borders (`SecondaryButton`), and confirm no dead "Check for Updates" button is present.

**Expected Results:**
- [x] Primary calls to action ("New Project", "Launch Selected Tool", "Seal for Delivery", "Download") prominently stand out in vibrant brand blue.
- [x] Secondary utility actions ("Add Local Project", "Add Remote Project", "Add Tool", "Change Version", "Browse", "Reset to Default", "Refresh") display dark slate surfaces with subtle borders.
- [x] Destructive actions ("Remove Project", "Remove Tool", installed tool "Remove") feature warning crimson borders and hover fills.
- [x] CheckButton controls render as clean toggle rows without solid button bars.

**Pass Criteria:**
- Visual hierarchy clearly distinguishes primary, secondary, and danger button actions across all three views.
- CheckButton toggles appear as lightweight rows rather than rectangular buttons.
- Hover, focus, and disabled states function properly for all theme type variations.

---

### Editor Test 20: Normalized Path Separators in User-Facing Labels and Placeholders

**Objective:** Verify that filesystem and project paths displayed in UI labels, list items, tooltips, placeholders, and dialogs consistently display uniform forward slashes without mixed Windows backslashes.

**Steps:**
1. Launch OGS Launcher in editor mode or standalone on Windows.
2. Projects Page - Project Library Path Normalization:
   - Check the project list entries in the Project Library list.
   - Verify that the path line beneath each project title displays forward slashes (e.g., `C:/Users/.../OGS_Projects/...` or `C:/Users/.../AppData/Local/OGS/Projects/...`) without mixed backslashes (`\`).
   - Hover over each project list item to display its tooltip.
   - Verify that the tooltip path string matches the normalized forward-slash display path without backslashes.
3. Projects Page - Project Explorer Header Normalization:
   - Select or open a project in the Project Library.
   - Inspect the Project Explorer title label above the file tree.
   - Verify that the header reads `Project Explorer - C:/Users/...` using clean forward slashes.
4. Projects Page - New Project Dialog Target Path:
   - Click "New Project" in the Projects page toolbar.
   - Inspect the instructions label inside the New Project modal dialog.
   - Verify the target creation folder path preview displays forward slashes without mixed backslashes.
   - Close or cancel the New Project dialog.
5. Primary Projects Folder and Project Offline Policy Path Normalization:
   - Navigate to the Settings page (click "Settings" in the sidebar).
   - Inspect the "Primary Projects Folder" LineEdit placeholder text: verify the default placeholder path displays forward slashes (e.g., `C:/Users/.../OGS_Projects`).
   - Return to Projects and switch to Project Details: inspect the "Project Offline Policy" status label ("Selected: ...").
   - Verify that the selected project path displays uniform forward slashes without backslashes.

**Expected Results:**
- [x] Project list item paths and item tooltips render with uniform forward slashes.
- [x] Project Explorer title label displays clean forward-slash path formatting.
- [x] New Project dialog instruction label path preview displays forward slashes.
- [x] Settings page Primary Projects Folder placeholder text and Project Details Selected Project path label display forward slashes.

**Pass Criteria:**
- No mixed Windows backslashes and Unix forward slashes appear in any user-facing path labels, tooltips, or placeholders.
- Path presentation is consistent across Projects and Settings pages.

---

### Editor Test 21: Project Details - Nested Sub-Tabs and Contextual Launch Controls

**Objective:** Verify that the Project Details pane organizes project workflows into three nested sub-tabs (`Toolchain`, `Explorer`, `Policy`), that `ProjectToolsList` and `ProjectExplorerTree` expand to utilize full vertical screen space, that `ExplorerLabel` cleanly truncates long paths without stretching the toolbar, and that launch buttons provide contextual enablement and dynamic action labels across both Toolchain and Explorer tabs.

**Steps:**
1. Launch the launcher and navigate to the Projects page.
2. Select a project in the Project Library (e.g., `samples/sample_project`) and switch to Tab 1 ("Project Details").
3. Verify that `ProjectDetailsTabs` displays three sub-tabs in order: `Toolchain` (Tab 0), `Explorer` (Tab 1), and `Policy` (Tab 2), defaulting to `Toolchain`.
4. Inspect the `Toolchain` sub-tab (Tab 0):
   - Verify `ToolchainHeaderLabel` ("Stack Toolchain" in 18px cyan accent) renders above `ProjectToolsList`.
   - Verify `ProjectToolsList` utilizes the full available vertical height (`size_flags_vertical = Control.SIZE_EXPAND_FILL`).
   - Verify `LaunchButton` is positioned at the bottom, starts disabled with prompt text `"Select a Tool to Launch"`.
   - Select an installed tool row (e.g. Godot) and confirm `LaunchButton` enables with `"Launch <Tool> <Version>"` (e.g. `"Launch Godot v4.7.2"`).
5. Switch to the `Explorer` sub-tab (Tab 1):
   - Verify `ExplorerToolbar` renders at the top with `ExplorerLabel`, `NewFolderBtn`, and `NewFileBtn`.
   - Verify `ProjectExplorerTree` utilizes the full vertical height (`size_flags_vertical = Control.SIZE_EXPAND_FILL`), allowing comfortable inspection of deep directory structures without cramped scrolling.
   - Verify `ExplorerLaunchButton` is positioned at the bottom, starts disabled with `"Select a Tool to Launch"`.
   - Select a recognized file or direct tool folder in `ProjectExplorerTree` (e.g. `project.godot`) and confirm `ExplorerLaunchButton` enables with `"Open <filename> in <Tool>"` (e.g. `"Open project.godot in Godot"`).
   - Test long directory path presentation on `ExplorerLabel`: verify that deeply nested paths truncate with an ellipsis (`...`) instead of pushing the toolbar buttons off-screen, and hover over `ExplorerLabel` to confirm the full path tooltip.
6. Click empty space in `ProjectExplorerTree` or in `ProjectToolsList`:
   - Verify active selections are cleared and the launch button reverts to `"Select a Tool to Launch"` in the disabled state.
7. Switch to the `Policy` sub-tab (Tab 2):
   - Verify `ProjectOfflineSettingsLabel` and `ProjectOfflineStatusLabel` render at the top.
   - Verify `OfflineModeContainer` and `ForceOfflineContainer` render with autowrapped helper descriptions.
   - Verify `PolicySpacer` provides vertical expanding room above `SealButton`.
   - Verify `SealButton` ("Seal for Delivery") is positioned at the bottom of the `Policy` sub-tab with `PrimaryButton` styling.

**Expected Results:**
- [x] `ProjectDetailsTabs` organizes Project Details into `Toolchain`, `Explorer`, and `Policy` sub-tabs.
- [x] Initial project selection leaves launch buttons disabled with `"Select a Tool to Launch"`.
- [x] Selecting a tool in `ProjectToolsList` updates `LaunchButton` to `"Launch <Tool Name> <Version>"` and enables it.
- [x] Selecting a recognized file in `ProjectExplorerTree` updates `ExplorerLaunchButton` to `"Open <filename> in <Tool Name>"` and enables it.
- [x] Clicking empty space in either pane restores `"Select a Tool to Launch"` in the disabled state.
- [x] `ProjectExplorerTree` expands vertically to provide expansive tree viewing without cramped scrolling.
- [x] Deep project directory paths truncate cleanly with an ellipsis and display the full path on hover tooltip.
- [x] `SealButton` ("Seal for Delivery") is co-located with offline policy settings at the bottom of the `Policy` sub-tab.

**Pass Criteria:**
- Dynamic launch button text accurately reflects active selection context across sub-tabs.
- All three sub-tabs render cleanly with full vertical expansion and proper button placement.
- Long paths do not cause toolbar overflow.

**If test fails:**
- Verify `ProjectDetailsTabs` node layout and sub-tab structure in `main.tscn`.
- Check `ProjectsController._update_launch_button_state()` and `_on_project_details_tab_changed()`.
- Confirm `ExplorerLabel` has `clip_text = true` and `text_overrun_behavior = 3`.

---

### Editor Test 22: Project Details - Project Offline Policy Toggles and Persistence

**Objective:** Verify that per-project offline policy toggles ("Offline mode" and "Force offline") are located under the Project Details Policy sub-tab with clear helper descriptions, synchronize dynamically with the selected project, persist changes directly to `ogs_config.json` on disk, and verify that the global Settings page contains no project-specific controls.

**Steps:**
1. Launch OGS Launcher and navigate to the Projects page.
2. In the Project Library tab, select a project (e.g., `samples/sample_project`).
3. Switch to the Project Details tab (double-click project card or click "Open Project").
4. Switch to the **"Policy"** sub-tab (`ProjectDetailsTabs/Policy`) and inspect the **"Project Offline Policy"** section:
   - Verify the section header renders in 18px cyan accent typography.
   - Verify the status label displays the normalized path of the active project: `"Selected: <normalized_path>"`.
   - Verify the "Offline mode" CheckButton renders with helper label: `"Blocks outbound network activity while this project is active; allows launching tools from the Central Library or local project stack."`.
   - Verify the "Force offline" CheckButton renders with helper label: `"Enforces strict air-gap isolation; requires and launches tools exclusively from the project's sealed local ogs_tools/ directory."`.
5. Toggle "Offline mode" to ON:
   - Verify the compact status bar offline badge updates to amber: `"Offline Mode: Enabled (offline_mode=true)"`.
   - Verify the sidebar footer status indicator updates to amber `"● Offline"`.
   - Inspect `<project_dir>/ogs_config.json` on disk and confirm `"offline_mode": true` is persisted.
6. Toggle "Force offline" to ON:
   - Verify the compact status bar offline badge updates to red: `"Offline Mode: Forced (force_offline=true)"`.
   - Inspect `<project_dir>/ogs_config.json` on disk and confirm `"force_offline": true` is persisted.
7. Return to the Project Library tab, remove or deselect the project:
   - Switch back to Project Details: verify both CheckButtons are disabled and unpressed, and status label displays `"No project selected"`.
8. Navigate to the **Settings** page:
   - Verify that no project-specific offline controls, labels, or toggles appear in Settings.
   - Confirm only global settings ("Projects Directory", "Mirror & Offline Repository") cards are present.

**Expected Results:**
- [x] Per-project offline policy controls reside directly under Project Details in PageProjects.
- [x] Clear, word-wrapped helper labels explain the distinction between network blocking and strict local air-gap isolation.
- [x] Toggling controls updates status bar badges, sidebar footer, and persists to `ogs_config.json` immediately.
- [x] UI controls disable and reset when no project is selected.
- [x] Settings page is strictly reserved for global, machine-wide configuration.

**Pass Criteria:**
- Project offline controls are accessible in Project Details with descriptive helper guidance.
- Policies persist to `ogs_config.json` on disk.
- Settings page contains no project-specific controls.

**If test fails:**
- Verify `ProjectOfflineSection` and its children in `main.tscn`.
- Check `ProjectsController._sync_project_offline_toggles()` and `_on_project_offline_setting_toggled()`.
- Confirm `OgsConfig.save_to_file()` writes successfully to `ogs_config.json`.

---

### Editor Test 23: Tools Page - Tool Card Layout, Scrollbar Margins, and Dynamic Tab Count Badges

**Objective:** Verify that tool cards render with compact 68px minimum height, elements are vertically centered with 14px horizontal separation, action buttons maintain 115x36 standard geometry, content margin containers prevent scrollbars from overlapping tool cards, and tab headers display accurate dynamic count badges ("Installed (X)" and "Download (Y)").

**Steps:**
1. Launch OGS Launcher in editor mode or standalone.
2. Navigate to the **Tools** page (click "Tools" in the sidebar).
3. Inspect the tab headers in `ToolsTabs`:
   - Verify the first tab title displays `"Installed (X)"` where X matches the number of installed tools in the local library.
   - Verify the second tab title displays `"Download (Y)"` where Y matches the total number of available tools discovered in the catalog.
4. Inspect the **Installed** tab:
   - For any installed tool card, verify the card panel height is compact (68px minimum height) without excessive empty dead space at the bottom.
   - Verify the 42x42 tool icon, tool name/size label column, and action button ("Remove") are vertically centered within the card row.
   - Verify 14px horizontal separation between the icon, text labels, and action button.
   - Verify the action button has consistent dimensions (115px wide by 36px tall).
   - If the installed list overflows vertically, inspect the right vertical scrollbar: confirm the scrollbar moves freely within the 14px margin without overlapping the right border or padding of the tool card panels.
5. Switch to the **Download** tab:
   - Verify tool cards render with matching compact 68px minimum height and vertical centering.
   - Verify "Download" (or "Installed [check]" / "Cancel") action buttons maintain standardized 115x36 dimensions.
   - Verify the 14px right margin keeps the vertical scrollbar completely separated from the card panels.
6. Install or remove a tool (or mock catalog population):
   - Verify that tab title count badges immediately update to reflect the new counts (e.g. "Installed (1)" and "Download (3)").

**Expected Results:**
- [x] Tab titles display dynamic count badges: `"Installed (X)"` and `"Download (Y)"`.
- [x] Tool cards maintain compact 68px height without bottom dead space.
- [x] Tool icons, labels, and action buttons are vertically centered within each card.
- [x] Action buttons maintain uniform 115x36 dimensions across all states.
- [x] Vertical scrollbars do not collide with or overlap tool card borders due to 14px right margin containers.
- [x] Tab count badges refresh automatically on tool installation, removal, or catalog refresh.

**Pass Criteria:**
- Tool cards render cleanly with centered content and standardized button geometry.
- Scrollbar clearance eliminates visual overlap on both tabs.
- Dynamic count badges accurately reflect catalog and library state.

**If test fails:**
- Verify `scripts/tools/tools_page_controller.gd` card creation geometry and vertical size flags (`Control.SIZE_SHRINK_CENTER`).
- Check `main.tscn` MarginContainer hierarchy and `margin_right = 14` under `ToolsTabs/Installed` and `ToolsTabs/Download`.
- Confirm `populate_tools_ui()` calculates and sets `ToolsTabs` titles via `set_tab_title()`.

---

### Editor Test 24: Tools Page - Dynamic Category Collapse and Installed Tab Empty-State View

**Objective:** Verify that empty tool category sections (Engine, 2D Tools, 3D Tools, Audio Tools, Code Tools) are dynamically hidden across Installed and Download tabs, category dividers appear strictly between visible sections without leading, trailing, or consecutive lines, and the Installed tab displays the dedicated empty-state view with direct Download navigation when zero tools are installed.

**Steps:**
1. Launch OGS Launcher with an empty Central Library (or fresh state).
2. Navigate to the **Tools** page (click "Tools" in the sidebar).
3. Confirm the **Installed** tab (`ToolsTabs/Installed`) is active:
   - Verify that all empty category section headers ("Engine", "2D Tools", "3D Tools", "Audio Tools", "Code Tools") and horizontal dividers are completely hidden.
   - Verify that `InstalledEmptyState` is visible, displaying:
     - Prominent accent title: `"No Tools Installed Yet"`.
     - Descriptive secondary text: `"Downloaded tools are stored in the Central Library for offline use across projects."`.
     - Primary action button: `"Browse Available Tools"`.
4. Click the **"Browse Available Tools"** button:
   - Verify that the active tab immediately switches to the **Download** tab (`ToolsTabs/Download`, tab index 1).
   - Verify that the tab bar highlight updates to the Download tab.
5. In the **Download** tab:
   - Verify that only category sections containing discoverable tools are displayed.
   - Verify that any category sections with zero tools remain hidden.
   - Verify that dividers (`HSeparator`) render strictly between visible category sections, with no leading, trailing, or consecutive stacked dividers.
6. Install a tool from the Download tab (e.g., Godot or Blender):
   - Switch back to the **Installed** tab.
   - Verify that `InstalledEmptyState` is now hidden.
   - Verify that `InstalledContent` is visible, displaying only the category section of the installed tool (e.g. "Engine" or "3D Tools").
   - Verify that empty category sections remain hidden and no unnecessary dividers appear.

**Expected Results:**
- [x] Installed tab displays the "No Tools Installed Yet" empty state view when Central Library has zero installed tools.
- [x] "Browse Available Tools" button navigates directly to the Download tab.
- [x] Empty category sections are dynamically hidden across both Installed and Download tabs.
- [x] Category dividers render strictly between visible sections (no leading, trailing, or stacked dividers).
- [x] Installing a tool automatically replaces the empty state with the populated category view.

**Pass Criteria:**
- Empty categories and redundant dividers are hidden cleanly without visual artifacts.
- Empty state view renders with proper typography and functional call to action.
- Tab navigation via the empty-state button works reliably.

**If test fails:**
- Check `scripts/tools/tools_page_controller.gd` helper methods `_update_category_sections_and_dividers()` and `_update_installed_empty_state()`.
- Verify `InstalledEmptyState` node structure and bindings in `main.tscn` and `main.gd`.
- Verify `_on_browse_available_tools_pressed()` signal connection.

---

### Editor Test 25: Settings Page - Section Cards, Aligned Form Labels, and Clear Buttons

**Objective:** Verify that the global Settings page organizes settings into two styled PanelContainer section cards ("Projects Directory" and "Mirror & Offline Repository"), form labels enforce a uniform 195px minimum width ensuring aligned text inputs, LineEdit fields include functional clear buttons, and dead controls are removed.

**Steps:**
1. Launch OGS Launcher and navigate to the **Settings** page (click "Settings" in the sidebar).
2. Inspect the **Projects Directory Card**:
   - Verify the card renders with dark background styling, subtle 1px border, 6px rounded corners, and 16px internal padding.
   - Verify the 18px cyan accent header reads "Projects Directory".
   - Verify the 13px muted helper text reads: "New and cloned projects default to this directory.".
   - Verify "Primary Projects Folder:" label aligns properly and the LineEdit input includes an embedded clear button.
3. Inspect the **Mirror & Offline Repository Card**:
   - Verify the card renders with matching dark background styling, subtle border, rounded corners, and padding.
   - Verify the 18px cyan accent header reads "Mirror & Offline Repository".
   - Verify the 13px muted helper text reads: "Configure local mirror archives and remote repository manifests used for offline tool installation.".
   - Verify "Mirror Root:" and "Remote Repo URL:" labels have identical 195px width alignment with "Primary Projects Folder:".
   - Verify all three LineEdit input fields begin at the exact same horizontal position without ragged offsets.
4. Test LineEdit clear buttons:
   - Type custom text into "Primary Projects Folder:", "Mirror Root:", or "Remote Repo URL:".
   - Notice the 'X' clear icon appears inside the right side of the text box.
   - Click the 'X' clear button and verify the input text clears immediately.
5. Verify dead controls are removed:
   - Verify that no "Check for Updates" button or "Network" label appears on the Settings page.

**Expected Results:**
- [x] Settings page displays two distinct PanelContainer section cards with rounded borders and padding.
- [x] All three form labels ("Primary Projects Folder:", "Mirror Root:", "Remote Repo URL:") align to 195px minimum width.
- [x] All three text input fields align to the exact same horizontal coordinate.
- [x] Embedded clear buttons function on all three LineEdit inputs.
- [x] Dead "Check for Updates" button and "Network" label are completely removed.

**Pass Criteria:**
- Section cards render cleanly without layout clipping or text overlap.
- Inputs align on a straight vertical axis.
- Clear buttons and browse/reset actions operate as expected.

**If test fails:**
- Verify `ProjectsCard`, `MirrorCard`, and `StyleBoxFlat_settings_card` in `main.tscn`.
- Check label `custom_minimum_size` properties in `main.tscn`.
- Confirm `clear_button_enabled = true` on `ProjectsRootPath`, `MirrorRootPath`, and `MirrorRepoPath`.

---

### Editor Test 26: Compact Confirmation Dialog Sizing, Status Visibility, and Input Validation

**Objective:** Verify that confirmation and creation dialogs (NewProjectDialog, RemoveProjectDialog, RemoveToolDialog, and NewFileDialog) open with compact content-fitted dimensions (420x150px) and 16px horizontal / 12px vertical internal margins, that RemoveToolDialog hides status and progress until removal is underway, that NewFileDialog and NewProjectDialog confirm buttons start disabled and enforce non-empty input, and that NewFileDialog instruction text previews inferred extensions and target subdirectories.

**Steps:**
1. Launch OGS Launcher in editor mode or standalone.
2. Projects Page - New Project Dialog:
   - Click "New Project" in the Projects page toolbar.
   - Verify the dialog opens with compact dimensions (420x150px) rather than an oversized viewport ratio.
   - Verify internal padding (16px horizontal, 12px vertical) keeps text and input fields from sitting flush against the dialog borders.
   - Verify the "Create" button starts disabled.
   - Type whitespace (spaces) into the project name field: verify the "Create" button remains disabled.
   - Type a valid project name: verify the "Create" button becomes enabled.
   - Backspace to empty: verify the "Create" button disables again.
   - Cancel and close the dialog.
3. Projects Page - Remove Project Dialog:
   - Select a project in the Project Library list (e.g. `samples/sample_project`).
   - Click "Remove Project".
   - Verify the confirmation dialog opens with compact 420x150px dimensions and centered content.
   - Verify "Remove" and "Cancel" buttons are aligned properly without excessive vertical dead space.
   - Cancel and close the dialog.
4. Tools Page - Remove Tool Dialog:
   - Navigate to the Tools page and select the "Installed" tab (with at least one installed tool).
   - Click "Remove" on an installed tool card.
   - Verify the dialog opens with compact 420x150px dimensions and 16px/12px internal content margins.
   - Verify that neither the status label nor the progress bar is visible on initial open.
   - Verify the "Remove" button is enabled and "Cancel" button is accessible.
   - (Optional) Confirm removal: verify the status label appears ("Removing <Tool> <Version>...") and the progress bar animates while removal is underway.
   - Cancel or allow removal to finish.
5. Project Details - New File Dialog:
   - Return to the Projects page, open a project (e.g., `samples/sample_project`), and switch to Tab 1 ("Project Details").
   - In the Project Explorer tree, select a subfolder (e.g. `assets/models` or a tool folder).
   - Click "New File" in the explorer toolbar.
   - Verify the dialog opens with compact 420x150px dimensions.
   - Verify the instructions label dynamically previews the target folder and inferred file extension (e.g. "Enter a file name (will be created as <name>.blend in assets/models/):").
   - Verify the "Create" button starts disabled.
   - Type whitespace into the file name field: verify the "Create" button remains disabled.
   - Type a file name: verify the "Create" button becomes enabled.
   - Cancel and close the dialog.

**Expected Results:**
- [x] NewProjectDialog, RemoveProjectDialog, RemoveToolDialog, and NewFileDialog open at compact 420x150px dimensions.
- [x] Internal margins (16px horizontal, 12px vertical) prevent content from sitting flush against dialog borders.
- [x] RemoveToolDialog status label and progress bar remain hidden until removal begins.
- [x] NewProjectDialog and NewFileDialog confirm buttons start disabled and remain disabled on empty/whitespace input.
- [x] NewFileDialog instructions label displays dynamic hints for target folder and inferred extension.

**Pass Criteria:**
- Dialog windows present a compact, balanced layout without excessive empty vertical space.
- Action buttons validate user input before enabling confirmation.
- Removal status text appears only when actively performing work or reporting errors.

**If test fails:**
- Verify `main.tscn` dialog sizing (`size = Vector2i(420, 150)`) and VBoxContainer offsets (`16, 12, -16, -48`).
- Check `ProjectCreationDialogController._on_new_project_pressed()` and `_on_new_project_name_changed()`.
- Check `ProjectsController._on_new_file_pressed()` instruction formatting and `_on_new_file_name_changed()`.
- Check `ToolsPageController._on_remove_tool_pressed()` status label visibility handling.

---

### Editor Test 27: Tools Page - Central Library Path & Management Warning Footer

**Objective:** Verify that the Installed tab on the Tools page displays a persistent footer showing the dynamically resolved Central Library path, includes clear warning text advising against manual modifications on disk, guarantees the vertical scrollbar terminates cleanly above the footer bar, contains no clickable buttons or links, and remains persistently visible across both empty and populated library states.

**Steps:**
1. Launch OGS Launcher in editor mode or standalone.
2. Navigate to the **Tools** page (click "Tools" in the sidebar).
3. Confirm the **Installed** tab (`ToolsTabs/Installed`) is active:
   - Verify that the tab layout contains a scrollable container (`InstalledScrollContainer`) and a bottom panel (`LibraryFooter`).
   - If tools are installed:
     - Verify installed tool cards appear within the scrollable area.
     - Scroll down to the bottom: confirm that the vertical scrollbar terminates cleanly above the footer bar and does not extend across the full window height.
   - If zero tools are installed:
     - Verify `InstalledEmptyState` is displayed within the scrollable container.
     - Verify the `LibraryFooter` panel remains persistently visible at the bottom of the tab.
4. Inspect the **LibraryFooter** panel:
   - Verify the panel is styled with `StyleBoxFlat_library_footer` (dark surface `Color(0.12, 0.14, 0.18, 0.8)`, subtle border `Color(0.2, 0.24, 0.3, 0.8)`, 6px corner radius, and 14px horizontal by 10px vertical content margins).
   - Verify the "Central Library:" label renders in high-contrast text (`Color(0.75, 0.82, 0.95)`).
   - Verify the resolved Central Library path label (`LibraryPathLabel`) displays the normalized absolute path to the library (e.g. `C:/Users/<User>/AppData/Local/OGS/Library`) using forward slashes.
   - Hover over the path label and confirm the tooltip displays the full path.
   - Verify the management warning label (`LibraryWarningLabel`) renders in amber accent text (`Color(0.9, 0.75, 0.45)`) reading: `"⚠️ Do not manually adjust or modify files in the Central Library directory on disk. Use the Tools screen to install and remove software."`.
   - Verify that there are no clickable buttons, links, or file explorer launch triggers inside the footer panel (path remains read-only).
5. Switch to the **Download** tab and install or remove a tool:
   - Return to the **Installed** tab.
   - Verify the footer remains visible without flicker, clipping, or overlapping controls.

**Expected Results:**
- [x] Installed tab incorporates a persistent bottom footer panel (`LibraryFooter`).
- [x] Central Library path dynamically resolves and formats with clean forward slashes.
- [x] Management warning label provides explicit guidance against direct disk modifications.
- [x] No clickable links or buttons exist within the footer panel (read-only safety).
- [x] Vertical scrollbar terminates cleanly above the footer panel.
- [x] Footer remains persistently visible in both empty (0 tools) and populated (1+ tools) states.

**Pass Criteria:**
- Footer renders with clean styling matching the dark launcher palette.
- Path and warning text format accurately without clipping.
- Scrollbar clearance eliminates any overlap between the scrollbar and the footer.

**If test fails:**
- Verify `Installed` hierarchy in `main.tscn` (`ToolsTabs/Installed` is `VBoxContainer` with `InstalledScrollContainer` and `LibraryFooter`).
- Check `ToolsPageController._update_library_footer()` path resolution via `PathResolver` and `PathUtils.format_for_display()`.
- Check `main.gd` UIDeps binding for `library_footer`, `library_path_label`, and `library_warning_label`.

---

### Editor Test 28: Dual-OS Linux Launch Semantics, Config Root Alignment & Case-Sensitive Containment (Ubuntu 26.04 LTS)

**Objective:** Verify that on Ubuntu 26.04 LTS (and Linux desktops), OGS Launcher aligns its configuration and Central Library under `~/.config/ogs-launcher`, launches VSCodium with `--no-sandbox` and `bin/git` settings wiring, launches unpacked AppImage tools via `AppRun`, opens Portable Git in an interactive terminal emulator, restores missing `+x` permissions before launch, and enforces case-sensitive path containment in Project Explorer.

**Prerequisites:**
- Ubuntu 26.04 LTS (or compatible Linux desktop) running OGS Launcher in editor or standalone mode.
- A project with `git`, `vscodium`, and at least one AppImage-based tool (e.g. `krita`, `gimp`, or `audacity`) in `ogs_stack.json`, with those tools installed in `~/.config/ogs-launcher/library/` (or local `ogs_tools/`).
- At least one supported Linux terminal emulator installed (`x-terminal-emulator`, `gnome-terminal`, `kgx`, `konsole`, `xfce4-terminal`, or `xterm`).

**Steps:**
1. **Config & Library Root Alignment (`~/.config/ogs-launcher`):**
   - Remove `~/.config/ogs-launcher` (after backing up any important data) and launch OGS Launcher.
   - Complete or skip the onboarding wizard.
   - Verify `ogs_wizard_complete.txt`, `ogs_launcher_settings.json`, `logs/`, and `library/` reside under `~/.config/ogs-launcher/` (not Godot's `user_data_dir/OGS` and not capitalized `Library/`).
   - Navigate to **Tools -> Installed** and confirm the `LibraryFooter` displays `~/.config/ogs-launcher/library`.
2. **VSCodium Launch & Portable Git Wiring (`--no-sandbox` + `bin/git`):**
   - Open a project that includes both `git` and `vscodium` in `ogs_stack.json`.
   - Select **VSCodium** in the Toolchain list and click **Launch**.
   - Verify VSCodium opens cleanly on Ubuntu 26.04 LTS without AppArmor user-namespace sandbox crashes (`--no-sandbox` passed in launch arguments).
   - Inspect `<project_dir>/.vscode/settings.json` and confirm `"git.enabled": true` and `"git.path"` points to `<git_tool_dir>/bin/git` (from local `ogs_tools/` if present, otherwise `~/.config/ogs-launcher/library/git/<version>/bin/git`), never `git-bash.exe`.
3. **Unpacked AppImage Tool Discovery (`AppRun`) & Pre-Launch Execute Guard:**
   - Ensure an unpacked AppImage tool (Krita, GIMP, or Audacity) exists in the Central Library without `ogs_metadata.json` (or test with `AppRun` present).
   - Optional permission guard test: run `chmod -x ~/.config/ogs-launcher/library/krita/<version>/AppRun` to strip execute bits.
   - Launch the tool from Project Details.
   - Verify `ToolLauncher` discovers `AppRun` (or `bin/gimp` / `gimp`), restores owner-execute permission (`+x`), logs `tool_execute_permission_repaired`, and launches the application cleanly.
4. **Interactive Portable Git Terminal Launch:**
   - Select **Git** in the Toolchain list and click **Launch**.
   - Verify a system terminal emulator opens (checked in order: `x-terminal-emulator`, `gnome-terminal`, `kgx`, `konsole`, `xfce4-terminal`, `xterm`) at `<project_dir>`.
   - In the opened terminal, run `pwd` and `which git` (or `git --version`) and confirm the working directory is `<project_dir>` and `PATH` begins with the portable Git `bin/` directory.
5. **Case-Sensitive Project Explorer Containment:**
   - Open the **Explorer** sub-tab in Project Details, right-click a valid project file or folder, and select **"Open in File Explorer"**.
   - Confirm the file manager opens the containing directory cleanly.
   - Confirm that case-mismatched paths outside the exact-case project root are rejected on Linux (verified via `tests/project_explorer_tests.gd`).

**Expected Results:**
- [x] Config files and Central Library align under `~/.config/ogs-launcher` (`library/` lowercase).
- [x] VSCodium launches cleanly on Ubuntu 26.04 LTS with `--no-sandbox` and writes `bin/git` to `.vscode/settings.json`.
- [x] Unpacked AppImages (`krita`, `gimp`, `audacity`) resolve `AppRun` and launch even if `+x` bits were stripped prior to launch.
- [x] Launching Portable Git opens an interactive terminal emulator rooted at `<project_dir>` with portable Git `bin/` prepended to `PATH`.
- [x] Project Explorer "Open in File Explorer" enforces case-sensitive containment on Linux.

**Pass Criteria:**
- All Linux-specific launch, path, and permission workflows succeed without AppArmor crashes, missing terminal hangs, or broken `git.path` references.

**If test fails:**
- Check `~/.config/ogs-launcher/logs/ogs_launcher.log` for `tool_launch_failed`, `tool_execute_permission_repair_failed`, or `linux_terminal_not_found`.
- Verify `main.gd` (`_resolve_ogs_root_path`, `_resolve_library_root_path`), `scripts/launcher/tool_launcher.gd`, and `scripts/projects/project_explorer.gd`.

---

### Editor Test 29: Dual-OS Linux Seal for Delivery (.tar.gz, Unix Permissions & Symlinks) (Ubuntu 26.04 LTS)

**Objective:** Verify that sealing a project on Ubuntu 26.04 LTS preserves Unix executable permissions (`0755`) and contained relative symlinks inside `ogs_tools/`, outputs `<Project>_Sealed_<Timestamp>.tar.gz`, and extracts cleanly on an air-gapped Linux host with all tools immediately runnable.

**Prerequisites:**
- Ubuntu 26.04 LTS (or compatible Linux desktop) running OGS Launcher.
- A ready project containing Portable Git (`git`, e.g. `dugite-native` with `bin/git` and `libexec/git-core/*`) and at least one unpacked AppImage or symlinked Linux tool (e.g. `krita`, `gimp`, or `godot`) installed in `~/.config/ogs-launcher/library/`.

**Steps:**
1. Open the project on the **Projects** page and switch to **Project Details -> Policy**.
2. Click **"Seal for Delivery"**.
3. Inspect the confirmation notice in `SealDialog`:
   - Confirm the advisory text specifies `"standalone .tar.gz archive"` (not `.zip`).
4. Click **Confirm**:
   - Confirm Step 1 displays `"Step 1/2: Copying tools (X of Y files)"` and Step 2 displays `"Step 2/2: Creating archive (X of Y files)"`.
5. When sealing completes:
   - Confirm `StatusLabel` shows `"✓ Project sealed successfully!"`.
   - Confirm `OutputLabel` displays `Archive: <Project>_Sealed_<Timestamp>.tar.gz` and the archive size.
   - Click **"Open Sealed Folder"** and confirm the Linux file manager opens the parent directory containing the `.tar.gz` archive.
6. Air-gapped extraction & verification:
   - Extract the archive in an isolated directory (or on a disconnected Ubuntu 26.04 LTS host):
     ```bash
     mkdir -p /tmp/sealed_verify && tar -xzf <Project>_Sealed_<Timestamp>.tar.gz -C /tmp/sealed_verify
     ```
   - Verify `ogs_config.json` has `"force_offline": true`.
   - Verify executable bits (`-rwxr-xr-x` / `0755`) and relative symlinks remain intact:
     ```bash
     ls -la /tmp/sealed_verify/ogs_tools/git_*/bin/git
     find /tmp/sealed_verify/ogs_tools -type l -exec ls -ld {} +
     ```
   - Open `/tmp/sealed_verify` in OGS Launcher with network disconnected and launch Portable Git and the configured engine/AppImage tool from **Toolchain**.

**Expected Results:**
- [x] Confirmation notice accurately references `.tar.gz` on Linux.
- [x] Progress phase transitions cleanly from `Step 1/2: Copying tools` to `Step 2/2: Creating archive`.
- [x] Output archive `<Project>_Sealed_<Timestamp>.tar.gz` is created and Open Sealed Folder opens its parent directory.
- [x] Extracted `ogs_tools/` binaries retain `0755` executable permissions and relative symlinks without dangling or absolute host-path links.
- [x] Portable Git (`bin/git`) and unpacked AppImage tools launch immediately on an air-gapped Ubuntu host.

**Pass Criteria:**
- Sealed `.tar.gz` extracts without permission or symlink errors and launches all pinned tools offline.

**If test fails:**
- Check `~/.config/ogs-launcher/logs/ogs_launcher.log` for `seal_symlink_rejected`, `seal_unix_permission_failed`, or `sealed_archive_failed`.
- Verify `/bin/tar` is available and `ProjectSealToolCopier`, `ProjectSealArchiver`, and `SealController` behave as expected.

---

## Summary: Editor Testing Checklist

After completing Editor Tests 1-29, fill in this table:

| Test | Status | Notes | Blockers |
|------|--------|-------|----------|
| 1: Startup & Onboarding | ✅/⚠️/❌ | | |
| 2: Load sample_project | ✅/⚠️/❌ | | |
| 3: Load sample_project_sealed | ✅/⚠️/❌ | | |
| 3.1: Add / Remove Tool Flow | ✅/⚠️/❌ | | |
| 3.2: Project Explorer Pruning | ✅/⚠️/❌ | | |
| 4: Mirror Config UI | ✅/⚠️/❌ | | |
| 5: Remote Repo Config | ✅/⚠️/❌ | | |
| 6: Seal Button States | ✅/⚠️/❌ | | |
| 7: Per-Tool Download Workflow | ✅/⚠️/❌ | | |
| 8: Seal Button & Real Seal | ✅/⚠️/❌ | | |
| 8.1: Active Seal Cancel & Rollback | ✅/⚠️/❌ | | |
| 9: Offline Tool Launch | ✅/⚠️/❌ | | |
| 10: Code Tooling & Launch | ✅/⚠️/❌ | | |
| 11: Project Tools List Launch | ✅/⚠️/❌ | | |
| 12: Stack-Aware Explorer & Double-Click | ✅/⚠️/❌ | | |
| 13: Debug MCP Visual QA Bridge | ✅/⚠️/❌ | | |
| 14: Primary Projects Folder & Auto-Config | ✅/⚠️/❌ | | |
| 15: Remote Git Cloner & URL Validation | ✅/⚠️/❌ | | |
| 16: Remote Project Toolbar & Modal Clone | ✅/⚠️/❌ | | |
| 17: Shell Margins & Typography Scale | ✅/⚠️/❌ | | |
| 18: Sidebar Redesign & Footer Sync | ✅/⚠️/❌ | | |
| 19: Semantic Buttons & CheckButton | ✅/⚠️/❌ | | |
| 20: Normalized Path Display | ✅/⚠️/❌ | | |
| 21: Contextual Launch & Split Layout | ✅/⚠️/❌ | | |
| 22: Project Details Offline Policy | ✅/⚠️/❌ | | |
| 23: Tools Page Cards & Badges | ✅/⚠️/❌ | | |
| 24: Tools Page Empty Categories & State | ✅/⚠️/❌ | | |
| 25: Settings Cards & Inputs | ✅/⚠️/❌ | | |
| 26: Compact Dialogs & Input Validation | ✅/⚠️/❌ | | |
| 27: Tools Page Library Footer & Path | ✅/⚠️/❌ | | |
| 28: Dual-OS Linux Launch & Config Root | ✅/⚠️/❌ | | |
| 29: Dual-OS Linux Seal for Delivery (.tar.gz) | ✅/⚠️/❌ | | |

---

# PART B: INSTALLED-BUILD TESTING

## Prerequisites (Installed Build)

- OGS Launcher exported as a Windows binary (ogs_launcher.exe or similar)
- Export includes all necessary DLLs, assets, and scripts
- Two sample projects available in `samples/` directory (relative to launcher or absolute path)
- Fresh state: launcher run with clean %LOCALAPPDATA%/OGS directory (simulate first user)
- Administrator access NOT required (launcher is portable)

### Achieving Fresh State for Installed Tests

Before running Installed Tests, clean up any previous launcher data to simulate a first-time user:

**IMPORTANT:** Back up any existing projects, tools, or settings you want to keep before deleting data. Fresh-state cleanup is destructive and cannot be undone.

**PowerShell One-Liner:**
```powershell
Remove-Item -Path "$env:LOCALAPPDATA\OGS" -Recurse -Force -ErrorAction SilentlyContinue; Write-Host "✓ Fresh state ready"
```

**Verification After Export:**
1. Double-click `ogs_launcher.exe` to launch the exported binary
2. The **Onboarding wizard must appear** (confirms first-run detection)
3. Check that `%LOCALAPPDATA%/OGS/` directory was created
4. Confirm `%LOCALAPPDATA%/OGS/Library/` is empty (no pre-populated tools)

If onboarding wizard does NOT appear, fresh state was not achieved. Repeat the cleanup and relaunch.

### Installed Test 1: Launcher Export & First Launch

**Objective:** Verify that the exported launcher binary starts correctly and detects first-run state.

**Steps:**
1. Build/export OGS Launcher as a standalone Windows executable
2. Place the executable and all supporting files in a clean directory
3. Ensure %LOCALAPPDATA%/OGS directory does NOT exist (simulating first user)
4. Launch the executable by double-clicking it
5. Observe window appearance and any dialogs

**Expected Results:**
- ✅ Launcher window opens without errors or crashes
- ✅ Window title bar shows "OGS Launcher" or similar
- ✅ All UI elements (sidebar buttons, page content) render correctly
- ✅ Projects page is default/active
- ✅ Onboarding wizard appears (welcome dialog)
- ✅ %LOCALAPPDATA%/OGS/Library directory is created automatically

**Pass Criteria:**
- Launcher binary is portable and runs without external dependencies
- First-run detection works (onboarding appears)
- Launcher creates required directories

**If test fails:**
- Check that all required DLLs are included in export
- Verify launcher binary is 64-bit (matches system architecture)
- Confirm %LOCALAPPDATA% path is correctly resolved on user's system

---

### Installed Test 2: Add sample_project (Development Mode)

**Objective:** Verify the same project-add behavior as Editor Test 2, but in installed context.

**Steps:**
1. Close onboarding wizard
2. Click **"Add Project"**
3. Navigate to `samples/sample_project` (adjust path if samples are in a different location)
4. Click **"Add Project"** in the folder picker
6. Observe state

**Expected Results:**
- ✅ Project loads without errors
- ✅ Tools list shows "godot v4.7.2" and "blender v4.5.7"
- ✅ Missing tools show **⚠️ yellow warning triangle** indicators
- ✅ "Seal for Delivery" button is disabled
- ✅ Status reflects missing tools: "Manifest loaded. 2 tool(s) missing..."
- ✅ Offline status shows: "Offline Mode: Disabled"

**Pass Criteria:**
- Same results as Editor Test 2, confirming editor and installed behavior are consistent
- Reproducible across multiple launches

**If test fails:**
- Compare results to Editor Test 2
- Check samples/sample_project/ paths are correctly resolved
- Verify file I/O works in installed context

---

### Installed Test 3: Settings Persistence Across Launches

**Objective:** Verify that launcher settings (mirror root, remote repo URL) persist between sessions.

**Steps:**
1. From Installed Test 1 (fresh launcher), navigate to Settings page
2. In "Mirror Root:" field, type or browse to a custom path (e.g., `C:\MyOGSMirror\`)
3. In "Remote Repo URL:" field, paste a test URL
4. Close the launcher completely
5. Wait a few seconds
6. Relaunch the launcher (double-click executable again)
7. Navigate back to Settings page
8. Check if your custom path and URL are still there

**Expected Results:**
- ✅ Custom mirror root path is preserved in "Mirror Root:" field
- ✅ Custom remote repo URL is preserved in "Remote Repo URL:" field
- ✅ Settings file (ogs_launcher_settings.json) exists in %LOCALAPPDATA%/OGS/
- ✅ Launcher starts reliably after settings are saved

**Pass Criteria:**
- Settings persist across launcher sessions
- No data corruption or loss of settings
- Launcher remains stable with custom settings

**If test fails:**
- Check that ogs_launcher_settings.json is created in user data directory
- Verify JSON serialization/deserialization works in installed context
- Confirm write permissions to %LOCALAPPDATA%

---

### Installed Test 4: Per-Tool Download — Real Tool Installation (Installed Binary)

**Objective:** Verify per-tool download workflow in exported binary when tool archives are available.

**Prerequisite:**
- Obtain tool archives (from official OGS mirror or create test archives)
- **Option A (Local Mirror):** Place them in %LOCALAPPDATA%/OGS/Mirror/ in the correct directory structure:
  ```
  %LOCALAPPDATA%/OGS/Mirror/
  ├── godot/
  │   └── 4.7.2/
  │       └── godot_4.7.2.zip
  └── blender/
      └── 4.5.7/
          └── blender_4.5.7.zip
  ```
- **Option B (Remote Repository):** Configure remote repository URL in Settings pointing to valid repository.json
- Ensure repository.json exists with matching tool entries

**Steps:**
1. Load sample_project on Projects page (should show tools with ⚠️ indicators)
2. Navigate to **Tools** page (click "Tools" button in sidebar)
3. Click **"Download"** tab
4. Observe available tools list (should show godot v4.7.2 and blender v4.5.7)
5. Click **"Download"** button next to godot v4.7.2
6. Watch progress bar as tool downloads/installs to %LOCALAPPDATA%/OGS/Library/
   - Verify download dialog displays 16px horizontal and 12px vertical padding, `#3B82F6` styled progress bar, and single authoritative status text without duplicate percentage text
7. Allow process to complete
8. Switch to **"Installed"** tab and verify godot v4.7.2 appears there
9. Return to **Projects** page
10. Reload sample_project and verify godot v4.7.2 no longer shows ⚠️ indicator

**Expected Results:**
- ✅ Tools page loads and shows available tools in Download tab
- ✅ "Download" button is visible and enabled for each available tool
- ✅ Clicking "Download" starts the installation process
- ✅ Download dialog opens with 16px/12px padding, custom `#3B82F6` progress bar, and single authoritative status text without duplicate percentage text
- ✅ Progress bar displays download/install percentage
- ✅ Other download buttons are disabled during active download
- ✅ Tool is extracted to %LOCALAPPDATA%/OGS/Library/godot/4.7.2/ correctly
- ✅ After completion, tool appears in "Installed" tab
- ✅ Projects page automatically updates to reflect tool availability
- ✅ No unhandled exceptions or crashes during download

**Pass Criteria:**
- Download workflow completes without intervention
- Tool is properly extracted and verified
- Projects page reflects updated library state

**If test fails:**
- Check that tool archives exist in expected mirror location
- Verify SHA-256 hashes in repository.json match actual archive files
- Confirm extraction/unzip logic works in installed context
- Check permissions for writing to %LOCALAPPDATA%
- Verify ToolsController.tool_list_updated signal triggers Projects refresh

---

### Installed Test 5: Seal for Delivery - Export Project

**Objective:** Verify the "Seal for Delivery" pre-seal confirmation workflow, borderless dialog chrome, and creation of a valid, portable archive.

**Prerequisite:**
- Completed Installed Test 4 (tools are in library)
- sample_project loaded with "Seal for Delivery" button enabled

**Steps:**
1. Click "Seal for Delivery" button on a ready project.
2. Verify `SealDialog` opens borderless without a top-right "X" close button, displaying a styled in-dialog header ("Seal for Delivery").
3. Inspect the confirmation view:
   - StatusLabel displays "Confirm Project Sealing"
   - OutputLabel displays target project name, canonical stack tools list (e.g. "• Godot v4.7.2", "• Blender v4.2.0"), and multi-minute packaging advisory notice
   - Confirm (PrimaryButton) and Cancel (SecondaryButton) action buttons are visible and enabled
   - Progress bar and "Open Sealed Folder" button remain hidden
4. Click "Cancel" and verify the modal dismisses cleanly without altering project files or launching a background thread.
5. Re-open by clicking "Seal for Delivery", then click "Confirm":
   - Observe in-place transition to progress view
   - `SealProgressBar` becomes visible and actively indeterminate
   - Modal action button displays enabled "Cancel" and secondary Cancel button is hidden
   - `StatusLabel` displays prominent 18px headline text ("Sealing project...") with neutral off-white styling (`#F3F4F6`)
6. Monitor status as sealing progresses:
   - "Sealing project... (Xs)"
   - OutputLabel shows stage information at 14px muted text (`#9CA3AF`)
7. When complete, note the sealing output summary:
   - `SealProgressBar` is hidden and modal action button transitions to "Close"
   - `StatusLabel` modulates to success green (`#22C55E`, "✓ Project sealed successfully!")
   - Output shows tools copied with canonical display names from `ToolCategoryMapper` (e.g., "• Godot v4.7.2", "• Blender v4.5.7")
   - Project size
   - Sealed archive path
8. Click "Open Sealed Folder" button to navigate to the result
9. Verify the sealed .zip file exists with a reasonable size (>100 MB likely)
10. Click "Close" to dismiss the dialog

**Expected Results:**
- ✅ Seal dialog renders borderless with rounded corners and styled in-dialog header without window titlebar close button
- ✅ Pre-seal confirmation state presents target project name, configured toolchain, and packaging advisory notice
- ✅ Cancel action aborts the operation and hides the dialog cleanly
- ✅ Confirm action transitions the dialog in-place into active progress
- ✅ Modal action button displays enabled "Cancel" during active packaging and transitions to enabled "Close" upon completion or cancellation
- ✅ `SealProgressBar` is visible during copying and cleanly hidden upon completion
- ✅ Final status shows: "✓ Project sealed successfully!" in success green (`#22C55E`)
- ✅ Output shows tools copied with canonical display names from `ToolCategoryMapper`
- ✅ Sealed .zip file is created in a user-visible location (e.g., user's Documents or Downloads)
- ✅ Sealed archive filename includes timestamp or project name (e.g., `sample_project_sealed_20260221.zip`)
- ✅ Archive size is substantial (confirms tools are embedded)
- ✅ File explorer opens to sealed archive location when "Open Sealed Folder" clicked

**Pass Criteria:**
- Seal workflow executes completely without crashes
- Sealed archive is created and is non-empty
- User can easily locate the sealed artifact

**If test fails:**
- Check for file system errors in console
- Verify write permissions to output directory
- Confirm ZIPPacker functionality works in installed context
- Check disk space availability

---

### Installed Test 6: Sealed Archive Portability — Extract & Launch

**Objective:** Verify that a sealed archive can be extracted on a different machine/path and launcher still works.

**Prerequisite:**
- Completed Installed Test 5 (sealed archive ready)

**Steps:**
1. Extract the sealed .zip file to a temporary directory (e.g., `C:\TestSealed\sample_project_sealed\`)
2. Inside the extracted folder, locate the OGS Launcher executable (should be at root or in a launcher subfolder)
3. Alternatively, if launcher is not included, use the same launcher executable from Installed Test 1
4. Launch the launcher from (or pointing to) the sealed project directory
5. Navigate to Projects page
6. Browse to the extracted sealed project folder
7. Click "Load"
8. Observe project state

**Expected Results:**
- ✅ Sealed project loads successfully
- ✅ Tools list shows embedded tools (godot, blender)
- ✅ Tool indicators show no warnings (⚠️ or ❌) since tools are present locally
- ✅ "Seal for Delivery" button is **disabled** (already sealed, no reason to reseal)
- ✅ Offline status shows: **"Offline Mode: Forced (force_offline=true)"** (from sealed config)
- ✅ Tools are shown as "available in library" (found in local ./ogs_tools/ directory)
- ✅ No network requests are made (launcher respects force_offline)

**Pass Criteria:**
- Sealed archive is portable and functional across different paths
- Offline enforcement is maintained
- No assumption about external resources

**If test fails:**
- Check that tool paths in sealed archive are correctly resolved
- Verify ogs_config.json with force_offline=true was copied into sealed archive
- Confirm path resolution works with relative paths in sealed context

---

### Installed Test 7: Network Isolation Verification (Optional Advanced)

**Objective:** Verify that no external network calls are made when offline mode is active (requires network monitoring).

**Prerequisite:**
- Network monitoring tool available (e.g., Wireshark, ProcessMonitor, or router logs)
- Sealed project loaded (with force_offline=true)

**Steps:**
1. Start network monitor to capture outbound connections from launcher
2. With sealed project loaded and force_offline=true:
   - Click "Launch" to attempt launching a tool (should be prevented)
   - Try to click any online-only button (if exists)
   - Navigate to Tools page and verify download buttons are disabled
3. Check network monitor for any external connections initiated by launcher

**Expected Results:**
- ✅ No outbound network connections are initiated by launcher.exe
- ✅ All network-dependent features are disabled or error gracefully
- ✅ No DNS lookups to external hosts

**Pass Criteria:**
- Launcher successfully enforces air-gap at network level
- Complies with sovereign/SIPR environment requirements

**If test fails:**
- Check OfflineEnforcer._set_offline() properly sets OGS_OFFLINE environment variable
- Verify SocketBlocker.open_tcp_client() denies all non-localhost connections
- Ensure no hardcoded HTTP requests are being made without offline check

---

## Summary: Installed-Build Testing Checklist

After completing Installed Tests 1-7, fill in this table:

| Test | Status | Notes | Blockers |
|------|--------|-------|----------|
| 1: Export & First Launch | ✅/⚠️/❌ | | |
| 2: Load sample_project | ✅/⚠️/❌ | | |
| 3: Settings Persistence | ✅/⚠️/❌ | | |
| 4: Per-Tool Download | ✅/⚠️/❌ | | |
| 5: Seal for Delivery | ✅/⚠️/❌ | | |
| 6: Sealed Archive Portability | ✅/⚠️/❌ | | |
| 7: Network Isolation | ✅/⚠️/❌ | Optional | |

---

### Console Debugging (Both Modes)

**In Editor Mode:**
- Check Godot Output panel (View → Output in editor)
- Look for SCRIPT ERROR, Parse Error, or Compile Error messages
- Expected (ignore): "ERROR: Parse JSON failed" during validation tests

**In Installed Mode:**
- Launcher writes logs to: `%LOCALAPPDATA%/OGS/logs/ogs_launcher.log`
- Check this file for structured JSON logs after each test
- Look for error entries with "error_code" or "error_message" fields

**Common Diagnostic Checks:**
```
# Check if library directories exist:
dir %LOCALAPPDATA%\OGS\Library\

# Check if settings persisted:
type %LOCALAPPDATA%\OGS\ogs_launcher_settings.json

# Check latest logs:
type %LOCALAPPDATA%\OGS\logs\ogs_launcher.log | findstr "error\|ERROR"
```

---

## Reporting Test Results

After each editor test, provide:
1. **Test number and name**
2. **Pass/Fail/Partial** status
3. **Observations** — what actually happened
4. **Blockers** — did this prevent the next test?
5. **Console output** — any errors seen

Example:
```
**Editor Test 2: Load sample_project — PASS ✅**

Observations:
- Project loaded successfully
- Tools list shows godot and blender correctly
- Missing tools show ⚠️ yellow warning indicators
- Seal button disabled with correct tooltip

Blockers: None
Console: No errors
```

After completing all editor tests, move to installed-build testing with same reporting format.

---

# PART C: RELEASE & CI WORKFLOW TESTING

## Release Test 1: Local Release Packaging & Smoke Check

**Objective:** Verify that the release packaging script runs deterministically locally, produces the expected directory structure, stamps Windows executable metadata, and calculates valid SHA-256 checksums.

**Prerequisites:**
- Godot 4.7.2 executable available in PATH or default install path
- `rcedit-x64.exe` available at `C:\Tools\rcedit-x64.exe`
- Passing test suite

**Steps:**
1. Open PowerShell at the repository root
2. Run packaging smoke check:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\release\build_release_package.ps1 -Version 0.0.0-smoke -SkipTests -SkipZip
   ```
3. Inspect the staging directory at `artifacts/release/OGS-Launcher-win64-0.0.0-smoke/`
4. Verify executable metadata:
   ```powershell
   $exe = "artifacts/release/OGS-Launcher-win64-0.0.0-smoke/OGS-Launcher.exe"
   (Get-Item $exe).VersionInfo | Format-List FileVersion, ProductVersion, CompanyName, ProductName, FileDescription
   ```
5. Run full packaging with ZIP and checksum generation:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\release\build_release_package.ps1 -Version 0.0.0-smoke -SkipTests
   ```
6. Verify checksum calculation:
   ```powershell
   $zip = "artifacts/release/OGS-Launcher-win64-0.0.0-smoke.zip"
   $sha = "artifacts/release/OGS-Launcher-win64-0.0.0-smoke.zip.sha256"
   $calcHash = (Get-FileHash -Path $zip -Algorithm SHA256).Hash.ToLower()
   $savedHash = (Get-Content $sha -Raw).Trim()
   Write-Host "Calculated: $calcHash"
   Write-Host "Saved:      $savedHash"
   ```

**Expected Results:**
- ✅ Script exits with exit code 0
- ✅ Staging directory contains `OGS-Launcher.exe`, `OGS-Launcher.pck`, and `README.txt`
- ✅ FileVersion is stamped as `0.0.0-smoke` and CompanyName as `Open Game Stack`
- ✅ Stamped `Images/logo.ico` icon is embedded in `OGS-Launcher.exe`
- ✅ Checksum file contains the exact lowercase SHA-256 hash matching the ZIP file

---

## Release Test 1.1: Linux Package Extraction, Permission, and Launch Check

**Objective:** Verify that the Linux release packaging script produces a valid `.tar.gz` bundle with `0755` executable permissions, matching SHA-256 checksum, and a launchable binary on Ubuntu/Linux x86_64.

**Prerequisites:**
- Ubuntu 22.04+ / 26.04 LTS x86_64 (or compatible Linux desktop)
- Godot 4.7.2 Stable Linux x86_64 binary and Linux export templates installed in `~/.local/share/godot/export_templates/4.7.2.stable/` (for local packaging) OR downloaded `OGS-Launcher-linux-x86_64-<version>.tar.gz` and `.tar.gz.sha256` release artifacts

**Steps:**
1. (If building locally) Run the Linux packaging script from the repository root:
   ```bash
   bash ./scripts/release/build_release_package.sh --version 0.0.0-smoke --skip-tests
   ```
2. Verify the SHA-256 checksum:
   ```bash
   (cd artifacts/release && sha256sum -c OGS-Launcher-linux-x86_64-0.0.0-smoke.tar.gz.sha256)
   ```
3. Inspect archive entries and confirm executable permissions (`-rwxr-xr-x`):
   ```bash
   tar -tzvf artifacts/release/OGS-Launcher-linux-x86_64-0.0.0-smoke.tar.gz
   ```
4. Extract the archive into a temporary test folder and confirm permissions on disk:
   ```bash
   mkdir -p /tmp/ogs_linux_test
   tar -xzf artifacts/release/OGS-Launcher-linux-x86_64-0.0.0-smoke.tar.gz -C /tmp/ogs_linux_test
   ls -la /tmp/ogs_linux_test/OGS-Launcher-linux-x86_64-0.0.0-smoke/
   ```
5. Launch the binary:
   ```bash
   cd /tmp/ogs_linux_test/OGS-Launcher-linux-x86_64-0.0.0-smoke
   ./OGS-Launcher.x86_64
   ```

**Expected Results:**
- ✅ `sha256sum -c` prints `OK` and exits with code 0
- ✅ `tar -tzvf` shows `OGS-Launcher-linux-x86_64-<version>/OGS-Launcher.x86_64` with `0755` (`-rwxr-xr-x`) permissions alongside `OGS-Launcher.pck` and `README.txt`
- ✅ `./OGS-Launcher.x86_64` launches cleanly without requiring a manual `chmod +x` step

---

## Release Test 2: GitHub Actions Automated Release Dispatch

**Objective:** Verify that `.github/workflows/release.yml` triggers via workflow_dispatch, validates input, executes dual-OS Windows and Linux builds and tests, tags the commit, and publishes the release.

**Prerequisites:**
- Remote `main` branch clean and passing CI
- GitHub CLI (`gh`) authenticated with repository write access
- Target semantic version (e.g., `0.3.0`) does not match an existing tag

**Steps:**
1. Ensure working directory is clean and up to date with `origin/main`
2. Verify latest CI run on `main` passed:
   ```powershell
   gh run list --workflow=ci.yml --branch=main --limit=1
   ```
3. Dispatch the release workflow:
   ```powershell
   gh workflow run release.yml -f version=<version> --ref main
   ```
4. Monitor the workflow execution:
   ```powershell
   gh run list --workflow=release.yml --limit=1
   gh run watch <run_id>
   ```
5. When complete, inspect the published release:
   ```powershell
   gh release view v<version> --json tagName,name,isPrerelease,assets
   ```

**Expected Results:**
- ✅ `build-win64` job succeeds: executes headless tests, exports release binary, patches metadata, and uploads `release-artifacts-win64`
- ✅ `build-linux64` job succeeds: executes headless tests, exports Linux binary, verifies `0755` permissions and `.tar.gz` checksum, and uploads `release-artifacts-linux64`
- ✅ `publish-release` job succeeds: tags `v<version>`, creates standard Latest release (not prerelease), attaches all four assets (`.zip`, `.zip.sha256`, `.tar.gz`, `.tar.gz.sha256`), and includes both SHA-256 checksums in release description
- ✅ No duplicate releases or orphan tags created on build failure

---

## Future Enhancement Areas (Not Tested Yet)

- Integration with Git LFS for tool distribution
- Hardened Godot build verification
- RMF evidence generation and audit logs
- Multi-project library management (when multiple projects use same tools)
- Custom tool addition (beyond standard profile)
- Tool version upgrade workflows

---

Last updated: **December 14, 2026** (Added Linux release package verification and Dual-OS GitHub Actions release dispatch steps)
